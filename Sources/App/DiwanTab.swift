import SwiftUI
import WebKit
import UserNotifications

/// Dīwān, mounted. The entire web ecosystem is the app — six apps, one queue,
/// the same code that runs everywhere, so there is no second version to
/// drift. ONE web view for the whole app, created once and never released:
/// the native tab bar only changes its hash, so switching tabs is instant and
/// nothing reloads. Inside the shell the page sheds its own chrome
/// (html.native in the web CSS) — the tab bar under your thumb is native.
struct DiwanTab: View {
    let route: String
    @ObservedObject private var shell = WebShell.shared

    var body: some View {
        ZStack {
            WebHost(route: route)
            if shell.phase != .ready { boot }
        }
        .background(Color(red: 0.04, green: 0.045, blue: 0.055).ignoresSafeArea())
    }

    /* The first paint belongs to the app, not to a white webview. And a phone
       with no signal deserves a sentence and a button, not a blank rectangle. */
    private var boot: some View {
        VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(red: 0.95, green: 0.91, blue: 0.85))
                    .frame(width: 34, height: 34).rotationEffect(.degrees(45))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color(red: 0.07, green: 0.086, blue: 0.12))
                    .frame(width: 17, height: 17).rotationEffect(.degrees(45))
            }
            Text("Dīwān").font(.system(size: 26, weight: .heavy))
            if shell.phase == .failed {
                Text("Could not reach the register.\nThe Train tab works without it.")
                    .font(.system(size: 13)).foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                Button("Try again") { shell.reload() }
                    .font(.system(size: 15, weight: .bold))
                    .padding(.horizontal, 22).padding(.vertical, 10)
                    .background(Theme.card2, in: Capsule())
                    .foregroundStyle(.white)
            } else {
                ProgressView().tint(Theme.dim)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.04, green: 0.045, blue: 0.055))
        .animation(.easeOut(duration: 0.25), value: shell.phase)
    }
}

private struct WebHost: UIViewRepresentable {
    let route: String
    func makeUIView(context: Context) -> WKWebView {
        let web = WebShell.shared.web
        WebShell.shared.route(route)
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {
        /* SwiftUI re-renders constantly; only an actual tab CHANGE is a
           navigation request. Routing on every update was yanking the webview
           home the moment a mounted app opened — the user tapped Compound and
           landed straight back on Dīwān. */
        if WebShell.shared.lastRequested != route { WebShell.shared.route(route) }
    }
}

/// The single web view and everything that talks through it.
@MainActor
final class WebShell: NSObject, ObservableObject, WKScriptMessageHandler,
                      WKNavigationDelegate, WKUIDelegate {
    static let shared = WebShell()
    static let base = "https://lorit0t.github.io/diwan/"

    enum Phase { case loading, ready, failed }
    @Published var phase: Phase = .loading

    let web: WKWebView
    private var loaded = false
    private var wantedRoute = "#/"
    /// The last route a tab actually asked for — the diff that separates a
    /// tab change from SwiftUI's routine re-renders.
    private(set) var lastRequested = "#/"
    /// A notification tap's destination, applied once the page can take it.
    var pendingDeepLink: String?
    /// The calendar day the page last loaded on. A register left open
    /// overnight is describing yesterday; foregrounding on a new day reloads.
    private var loadedOn = DateKey.string()
    private let haptic = UIImpactFeedbackGenerator(style: .medium)

    override private init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.addUserScript(WKUserScript(
            source: "window.DIWAN_NATIVE = 1;",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = .clear
        /* Mounted apps are full navigations in the shell (iOS cannot scroll an
           iframe), so the way back must be a native one: the edge-swipe every
           iOS user already has in their thumb. */
        web.allowsBackForwardNavigationGestures = true
        super.init()
        cfg.userContentController.add(self, name: "diwan")
        web.navigationDelegate = self
        web.uiDelegate = self

        /* Pull-to-refresh — the gesture every iOS thumb already knows. */
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in
            self?.reload()
            refresh.endRefreshing()
        }, for: .valueChanged)
        web.scrollView.refreshControl = refresh

        web.load(URLRequest(url: URL(string: Self.base + "#/")!))

        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in WebShell.shared.wake() } }
        /* The session just ended — ask the page for a fresh queue so the Day
           card returns to the lock screen without waiting for a foreground. */
        NotificationCenter.default.addObserver(
            forName: .init("pp.workout.ended"), object: nil, queue: .main
        ) { _ in Task { @MainActor in
            WebShell.shared.web.evaluateJavaScript(
                "window.__DIWAN_Q && window.webkit?.messageHandlers?.diwan && (async()=>{const NB=await import('./js/native.js');NB.publish(window.__DIWAN_Q);})();",
                completionHandler: nil)
        } }
    }

    /// Coming back to the foreground. Two staleness rules, both about honesty:
    /// a new calendar day means the whole register is describing yesterday, so
    /// reload; otherwise just deliver what is owed. The reload also picks up
    /// deploys, so the app stays current without ever being asked.
    func wake() {
        if DateKey.string() != loadedOn {
            reload()
        } else {
            deliverAll()
        }
    }

    func reload() {
        phase = .loading
        loaded = false
        /* revalidate rather than trust a 10-minute-old cache */
        web.load(URLRequest(url: URL(string: Self.base + lastRequested)!,
                            cachePolicy: .reloadRevalidatingCacheData))
    }

    func route(_ hash: String) {
        lastRequested = hash
        wantedRoute = hash
        guard loaded else { return }
        /* A tab tap means "Dīwān, this view." If the shell is currently parked
           on a mounted sibling app — a full navigation, not an iframe — setting
           a hash there would route the wrong app, so come home first. */
        if web.url?.absoluteString.hasPrefix(Self.base) == true {
            web.evaluateJavaScript("location.hash = '\(hash)';", completionHandler: nil)
        } else {
            web.load(URLRequest(url: URL(string: Self.base + hash)!))
        }
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if web.url == nil || web.url?.absoluteString.hasPrefix(Self.base) == true {
            phase = .failed
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        phase = .ready
        loadedOn = DateKey.string()
        /* Apply the pending tab ONLY when the page that just finished is Dīwān.
           Calling route() unconditionally here was the bug that made mounted
           apps impossible to open: the gate navigated to Compound, Compound
           finished loading, and this handler promptly loaded Dīwān back over
           it. A mounted sibling finishing is not a request to go home. */
        if web.url?.absoluteString.hasPrefix(Self.base) == true {
            web.evaluateJavaScript("location.hash = '\(wantedRoute)';", completionHandler: nil)
        }
        deliverAll()
    }

    /// Everything owed to the page, in one breath: pending lock-screen ticks,
    /// the watch's morning, and any native workout sessions.
    func deliverAll() {
        let pending = TickQueue.pending()
        if !pending.isEmpty { send(["type": "ticks", "keys": pending]) }
        pushHealth()
        pushSessions()
        if let link = pendingDeepLink {
            pendingDeepLink = nil
            if link.hasPrefix("#") { route(link) }
            else if let url = URL(string: link), link.hasPrefix(Self.base) {
                web.load(URLRequest(url: url))
            } else if !link.isEmpty {
                /// Another app's URL becomes Dīwān's mounted route, same as the
                /// web's own inward() — six lines, duplicated knowingly: the
                /// alternative is a bridge round-trip before every navigation.
                for (id, _) in DayCoordinator.appNames {
                    let prefix = "https://lorit0t.github.io/" + (id == "gc" ? "charisma-gym" : id) + "/"
                    if link.hasPrefix(prefix) {
                        let tail = String(link.dropFirst(prefix.count))
                        let enc = tail.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                        route("#/in/\(id)" + (enc.isEmpty ? "" : "~" + enc))
                        break
                    }
                }
            }
        }
    }

    private func send(_ o: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: o),
              let j = String(data: d, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.diwanFromNative && window.diwanFromNative(\(j)); 0",
                               completionHandler: nil)
    }

    /* The ecosystem's own pages may capture the mic — Charisma Gym's call is
       the one feature in six apps that needs a device. Granting here skips
       WebKit's per-origin sheet; the SYSTEM microphone prompt still appears
       exactly once, which is the consent that matters. Any other origin gets
       the default treatment. */
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == "lorit0t.github.io" ? .grant : .prompt)
    }

    /* A link that leaves the ecosystem belongs in Safari — the shell frames
       the six apps, not the whole internet. target=_blank would otherwise be
       silently dead: WKWebView has no tabs to open one in. */
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { UIApplication.shared.open(url) }
        return nil
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard navigationAction.targetFrame?.isMainFrame != false,
              let url = navigationAction.request.url,
              let host = url.host,
              url.scheme?.hasPrefix("http") == true,
              host != "lorit0t.github.io" else { return .allow }
        await UIApplication.shared.open(url)
        return .cancel
    }

    // ── page → shell ──
    func userContentController(_ ucc: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "diwan", let body = message.body as? [String: Any] else { return }
        switch body["type"] as? String {
        case "queue":
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoPlain = ISO8601DateFormatter()
            let rows = ((body["items"] as? [[String: Any]]) ?? []).map { i in
                QRow(key: i["key"] as? String ?? "",
                     label: i["label"] as? String ?? "",
                     ico: i["ico"] as? String ?? "◈",
                     app: i["app"] as? String ?? "",
                     at: (i["at"] as? String).flatMap { iso.date(from: $0) ?? isoPlain.date(from: $0) },
                     done: i["done"] as? Bool ?? false,
                     tickable: i["tickable"] as? Bool ?? false,
                     hash: i["hash"] as? String,
                     brief: i["brief"] as? String ?? "")
            }
            let moments = ((body["moments"] as? [[String: Any]]) ?? []).compactMap { m -> Moment? in
                guard let id = m["id"] as? String,
                      let title = m["title"] as? String,
                      let atS = m["at"] as? String,
                      let at = iso.date(from: atS) ?? isoPlain.date(from: atS) else { return nil }
                return Moment(id: id, title: title, body: m["body"] as? String ?? "",
                              at: at, url: m["url"] as? String)
            }
            DayCoordinator.shared.take(
                date: body["date"] as? String ?? "",
                rows: rows,
                doneN: body["done"] as? Int ?? 0,
                total: body["total"] as? Int ?? rows.count,
                moments: moments)
        case "ack":
            TickQueue.ack((body["keys"] as? [String]) ?? [])
        case "haptic":
            /* A tick that lands should be FELT — the physical half of the
               green box filling in. */
            haptic.impactOccurred()
        default: break
        }
    }

    // ── the watch's morning ──
    private func pushHealth() {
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
            send(o)
        }
    }

    // ── native lifting, reconciled into Compound's own store ──
    /// Last seven days of native sessions, as plain rows the page merges
    /// per-set (done wins, absence never erases). Same ids on both sides, so
    /// this is a merge, not a translation.
    private func pushSessions() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
        let sessions = WorkoutEngine.shared.allSessions().filter { s in
            guard let d = DateKey.fmt.date(from: s.date) else { return false }
            return d > cutoff && s.loggedCount > 0
        }
        guard !sessions.isEmpty else { return }
        let payload: [[String: Any]] = sessions.map { s in
            var sets: [String: [[String: Any]]] = [:]
            for (ex, rows) in s.sets {
                sets[ex] = rows.map { r in
                    var o: [String: Any] = ["done": r.done]
                    if let w = r.weight { o["w"] = w }
                    if let rp = r.reps { o["reps"] = rp }
                    if let ri = r.rir { o["rir"] = ri }
                    return o
                }
            }
            var o: [String: Any] = ["dayId": s.dayID, "date": s.date, "sets": sets]
            if let a = s.startedAt { o["startedAt"] = Int(a.timeIntervalSince1970 * 1000) }
            if let b = s.finishedAt { o["finishedAt"] = Int(b.timeIntervalSince1970 * 1000) }
            return o
        }
        send(["type": "sessions", "sessions": payload])
    }
}

/// Notification taps and the Done action. Registered once at app start.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let key = info["key"] as? String ?? ""
        if response.actionIdentifier == "DONE" {
            /// Same path as the lock-screen button: record, advance, let the
            /// page make it true. The phone can stay locked.
            TickQueue.add(key)
            await DayCoordinator.shared.optimisticTick(key: key)
        } else {
            await MainActor.run {
                WebShell.shared.pendingDeepLink = info["hash"] as? String ?? ""
                /* Land the user ON the web surface — routing the webview while
                   the Train tab stays fronted is a deep link into a hidden
                   room. */
                NotificationCenter.default.post(name: .init("diwan.showWeb"), object: nil)
                WebShell.shared.deliverAll()
            }
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }
}
