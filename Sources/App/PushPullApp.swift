import SwiftUI
import UserNotifications

@main
struct PushPullApp: App {
    @StateObject private var engine = WorkoutEngine.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .preferredColorScheme(.dark)
                .tint(Theme.push)
                .onOpenURL { url in
                    /* diwan://open?to=<encoded destination> — the Day card's
                       tap. The page's own inward routing does the rest. */
                    guard url.scheme == "diwan" else { return }
                    let to = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "to" })?.value?
                        .removingPercentEncoding ?? ""
                    Task { @MainActor in
                        WebShell.shared.pendingDeepLink = to
                        NotificationCenter.default.post(name: .init("diwan.showWeb"), object: nil)
                        WebShell.shared.deliverAll()
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var engine: WorkoutEngine
    @State private var tab = "today"

    /* The web page is the app; the native bar is the navigation. One WKWebView,
       created once, held alive underneath every tab — switching only moves its
       hash, so tabs are instant and nothing reloads. Train is the one native
       destination, because per-set logging with a wall-clock rest timer and a
       workout Live Activity is the one thing genuinely better done natively;
       its old Split and Log screens live inside it under a segmented control. */
    private static let webTabs: [(id: String, hash: String, label: String, icon: String)] = [
        ("today", "#/",      "Today", "square.grid.2x2.fill"),
        ("log",   "#/log",   "Log",   "calendar"),
        ("apps",  "#/apps",  "Apps",  "circle.hexagongrid.fill"),
        ("data",  "#/data",  "Data",  "arrow.triangle.2.circlepath")
    ]

    var body: some View {
        VStack(spacing: 0) {
            if let d = Provisioning.daysLeft { ExpiryBanner(days: d) }
            ZStack {
                DiwanTab(route: Self.webTabs.first { $0.id == tab }?.hash ?? "#/")
                    .opacity(tab == "train" ? 0 : 1)
                if tab == "train" { TrainRoot() }
            }
            bar
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { _ = NotificationRouter.shared
            UNUserNotificationCenter.current().delegate = NotificationRouter.shared }
        .onReceive(NotificationCenter.default.publisher(for: .init("diwan.showWeb"))) { _ in
            tab = "today"   // a deep link lands on the web surface, wherever we were
        }
    }

    private var bar: some View {
        HStack {
            ForEach(Self.webTabs, id: \.id) { t in
                tabButton(t.id, t.label, t.icon)
                if t.id == "log" { tabButton("train", "Train", "figure.strengthtraining.traditional") }
            }
        }
        .padding(.top, 9).padding(.bottom, 2)
        .background(Theme.card.ignoresSafeArea(edges: .bottom))
        .overlay(Rectangle().fill(Theme.line).frame(height: 1), alignment: .top)
    }

    private func tabButton(_ id: String, _ label: String, _ icon: String) -> some View {
        Button { tab = id } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 19))
                Text(label).font(.system(size: 10, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(tab == id ? Color.white : Theme.dimmer)
        }
    }
}

/// The native trainer, whole: session today, the split, the history — one tab.
struct TrainRoot: View {
    @State private var section = 0
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $section) {
                Text("Session").tag(0); Text("Split").tag(1); Text("History").tag(2)
            }
            .pickerStyle(.segmented).padding(.horizontal, 16).padding(.top, 8)
            switch section {
            case 1: SplitView()
            case 2: HistoryView()
            default: TodayView()
            }
        }
        .background(Theme.bg)
    }
}

enum Theme {
    static let bg     = Color(red: 0.043, green: 0.047, blue: 0.055)
    static let card   = Color(red: 0.086, green: 0.094, blue: 0.114)
    static let card2  = Color(red: 0.11,  green: 0.122, blue: 0.149)
    static let line   = Color.white.opacity(0.09)
    static let push   = Color(red: 1.0,  green: 0.30, blue: 0.18)
    static let pull   = Color(red: 0.24, green: 0.55, blue: 1.0)
    static let ok     = Color(red: 0.18, green: 0.80, blue: 0.44)
    static let dim    = Color.white.opacity(0.55)
    static let dimmer = Color.white.opacity(0.33)

    static func accent(_ kind: String) -> Color { kind == "pull" ? pull : push }
}

extension View {
    func ppCard() -> some View {
        self.background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

func fmtWeight(_ w: Double) -> String {
    w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w)
}
