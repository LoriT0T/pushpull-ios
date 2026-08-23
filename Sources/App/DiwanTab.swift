import SwiftUI
import WebKit
import ActivityKit
import UserNotifications

/// Dīwān, mounted. The entire web ecosystem is the app — six apps, one queue,
/// the same code that runs everywhere else, so there is no second version to
/// drift. Native's job is only what the web cannot do on iOS: the Lock Screen,
/// real notifications, and the watch.
struct DiwanTab: View {
    var body: some View {
        DiwanWebView()
            .ignoresSafeArea(edges: .bottom)
            .background(Color(red: 0.04, green: 0.045, blue: 0.055).ignoresSafeArea())
    }
}

struct DiwanWebView: UIViewRepresentable {
    static let url = URL(string: "https://lorit0t.github.io/diwan/#/")!

    func makeCoordinator() -> Bridge { Bridge() }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        /// The page needs to know it is inside the app before its own scripts
        /// run, so the bridge module activates on first paint, not on a retry.
        let marker = WKUserScript(source: "window.DIWAN_NATIVE = 1;",
                                  injectionTime: .atDocumentStart, forMainFrameOnly: true)
        cfg.userContentController.addUserScript(marker)
        cfg.userContentController.add(context.coordinator, name: "diwan")

        let web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = context.coordinator
        context.coordinator.web = web
        web.load(URLRequest(url: Self.url))

        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in context.coordinator.pushHealth() } }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    /// Web → native and back. The page posts its computed queue after every
    /// build; native turns that into the Day activity and the day's local
    /// notifications, and pushes watch data the other way.
    @MainActor
    final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        weak var web: WKWebView?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            pushHealth()
        }

        func userContentController(_ ucc: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "diwan",
                  let body = message.body as? [String: Any],
                  body["type"] as? String == "queue" else { return }
            DayCoordinator.shared.take(body)
        }

        /// The watch's morning, injected into the ecosystem. The page decides
        /// what to do with it — writes go through Compound's own store there,
        /// so the app never invents a storage shape.
        func pushHealth() {
            Task {
                await Health.shared.refresh()
                guard let s = Health.shared.summary else { return }
                var o: [String: Any] = ["type": "health"]
                let f = DateFormatter(); f.dateFormat = "HH:mm"
                if let end = s.sleepEnd { o["wake"] = f.string(from: end) }
                if let h = s.sleepHours { o["sleepH"] = (h * 10).rounded() / 10 }
                if let r = s.restingHR { o["rhr"] = Int(r) }
                if let v = s.hrvMs { o["hrv"] = Int(v) }
                if let st = s.steps { o["steps"] = st }
                o["aerobicMin"] = s.workouts.filter(\.aerobic).reduce(0) { $0 + $1.minutes }
                o["workouts"] = s.workouts.map { ["kind": $0.kind, "minutes": $0.minutes, "aerobic": $0.aerobic] }
                guard let data = try? JSONSerialization.data(withJSONObject: o),
                      let json = String(data: data, encoding: .utf8) else { return }
                _ = try? await web?.evaluateJavaScript(
                    "window.diwanFromNative && window.diwanFromNative(\(json)); 0")
            }
        }
    }
}

struct QRow {
    let label: String; let ico: String; let app: String
    let at: Date?; let done: Bool
}

/// One activity per day, one batch of notifications per queue build.
@MainActor
final class DayCoordinator {
    static let shared = DayCoordinator()
    private var askedNotifs = false

    func take(_ body: [String: Any]) {
        let date = body["date"] as? String ?? ""
        let items = (body["items"] as? [[String: Any]]) ?? []
        let doneN = body["done"] as? Int ?? 0
        let total = body["total"] as? Int ?? items.count

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        let rows: [QRow] = items.map {
            let atStr = $0["at"] as? String
            return QRow(label: $0["label"] as? String ?? "",
                ico: $0["ico"] as? String ?? "◈",
                app: $0["app"] as? String ?? "",
                at: atStr.flatMap { iso.date(from: $0) ?? isoPlain.date(from: $0) },
                done: $0["done"] as? Bool ?? false)
        }

        let now = Date()
        let open = rows.filter { !$0.done }
        /// "Next" the way the page means it: the first open timed thing still
        /// ahead (or the most recently passed), else the first open row.
        let timed = open.filter { $0.at != nil }.sorted { $0.at! < $1.at! }
        let next = timed.first { $0.at! > now } ?? timed.last ?? open.first
        let after = timed.filter { $0.at! > now }.dropFirst().first

        updateActivity(date: date, next: next.map {
            DayAttributes.ContentState(
                nextLabel: $0.label, nextIco: $0.ico, nextApp: appName($0.app),
                nextAt: $0.at, afterLabel: after.map { "\($0.ico) \($0.label)" },
                doneN: doneN, total: total, allDone: false)
        } ?? DayAttributes.ContentState(
            nextLabel: "The day is closed", nextIco: "✓", nextApp: "Dīwān",
            nextAt: nil, afterLabel: nil, doneN: doneN, total: total, allDone: true))

        scheduleNotifications(rows: open.filter { $0.at != nil && $0.at! > now })
    }

    private func appName(_ id: String) -> String {
        ["compound": "Compound", "jamal": "Jamāl", "anbiq": "Anbīq",
         "sakina": "Sakina", "gc": "Charisma Gym", "afaq": "Āfāq", "diwan": "Dīwān"][id] ?? id
    }

    private func updateActivity(date: String, next: DayAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        Task {
            // yesterday's day is over wherever it got to
            for a in Activity<DayAttributes>.activities where a.attributes.date != date {
                await a.end(nil, dismissalPolicy: .immediate)
            }
            if let a = Activity<DayAttributes>.activities.first(where: { $0.attributes.date == date }) {
                await a.update(ActivityContent(state: next, staleDate: nil))
            } else {
                _ = try? Activity.request(attributes: DayAttributes(date: date),
                                          content: ActivityContent(state: next, staleDate: nil))
            }
        }
    }

    /// The page already decided what is due and when; these are just its times,
    /// delivered by the OS — which, unlike web push on iOS, needs no Home
    /// Screen install and survives the app being closed.
    private func scheduleNotifications(rows: [QRow]) {
        let center = UNUserNotificationCenter.current()
        if !askedNotifs {
            askedNotifs = true
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
        center.getPendingNotificationRequests { pending in
            let ours = pending.map(\.identifier).filter { $0.hasPrefix("diwan.") }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            for r in rows.prefix(30) {
                guard let at = r.at else { continue }
                let c = UNMutableNotificationContent()
                c.title = "\(r.ico) \(r.label)"
                c.body = self.appNameStatic(r.app)
                c.sound = .default
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                let req = UNNotificationRequest(
                    identifier: "diwan." + r.label.prefix(40) + at.description,
                    content: c, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
                center.add(req)
            }
        }
    }
    private nonisolated func appNameStatic(_ id: String) -> String {
        ["compound": "Compound", "jamal": "Jamāl", "anbiq": "Anbīq",
         "sakina": "Sakina", "gc": "Charisma Gym", "afaq": "Āfāq", "diwan": "Dīwān"][id] ?? id
    }
}
