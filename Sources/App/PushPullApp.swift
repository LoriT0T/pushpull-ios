import SwiftUI

@main
struct PushPullApp: App {
    @StateObject private var engine = WorkoutEngine.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .preferredColorScheme(.dark)
                .tint(Theme.push)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var engine: WorkoutEngine

    var body: some View {
        /* Dīwān first: the register over all six apps is the front door, exactly
           as it is on the web. The native trainer keeps its tabs because per-set
           logging with a wall-clock rest timer and a workout Live Activity is
           the one thing genuinely better done natively. */
        TabView {
            DiwanTab()
                .tabItem { Label("Dīwān", systemImage: "square.grid.2x2.fill") }
            TodayView()
                .tabItem { Label("Train", systemImage: "figure.strengthtraining.traditional") }
            SplitView()
                .tabItem { Label("Split", systemImage: "list.bullet.rectangle.fill") }
            HistoryView()
                .tabItem { Label("Log", systemImage: "chart.line.uptrend.xyaxis") }
        }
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
