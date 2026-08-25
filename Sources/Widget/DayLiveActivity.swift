import SwiftUI
import WidgetKit
import ActivityKit

/// The day on the Lock Screen: what is next, when, how far through — and a
/// Done button when (and only when) the task is honestly tickable. One
/// glance, one tap, no unlock: the whole point of merging six apps into one
/// queue.
struct DayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DayAttributes.self) { context in
            lockScreen(context.state)
                .activityBackgroundTint(Color(red: 0.05, green: 0.055, blue: 0.07))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(deepLink(context.state))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.next?.ico ?? "✓").font(.system(size: 28))
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.next?.label ?? "The day is closed")
                            .font(.system(size: 15, weight: .bold)).lineLimit(1)
                        Text(context.state.next?.app ?? "Dīwān")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let at = context.state.next?.at {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(at, style: .time).font(.system(size: 14, weight: .heavy))
                            Text(at, style: .relative).font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }.padding(.trailing, 6)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        bar(context.state)
                        doneButton(context.state)
                    }.padding(.horizontal, 6)
                }
            } compactLeading: {
                Text(context.state.next?.ico ?? "✓").font(.system(size: 15))
            } compactTrailing: {
                if let at = context.state.next?.at {
                    Text(at, style: .time).font(.system(size: 12, weight: .bold))
                } else {
                    Text("\(context.state.doneN)/\(context.state.total)")
                        .font(.system(size: 12, weight: .bold))
                }
            } minimal: {
                Text(context.state.next?.ico ?? "✓").font(.system(size: 14))
            }
        }
    }

    /// A tap on the card lands inside the next task's own app — the row's
    /// destination rides the activity state, carried through a diwan:// link.
    private func deepLink(_ s: DayAttributes.ContentState) -> URL? {
        guard let h = s.next?.hash,
              let enc = h.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        else { return URL(string: "diwan://open") }
        return URL(string: "diwan://open?to=\(enc)")
    }

    @ViewBuilder private func lockScreen(_ s: DayAttributes.ContentState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(s.next?.ico ?? "✓").font(.system(size: 30))
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.next?.label ?? "The day is closed")
                        .font(.system(size: 17, weight: .heavy)).lineLimit(1)
                    Text(s.next.map(\.app) ?? "Everything ticked.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                if let at = s.next?.at {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(at, style: .time).font(.system(size: 19, weight: .heavy))
                        Text(at, style: .relative).font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 12) {
                bar(s)
                doneButton(s)
            }
            if let after = s.after {
                Text("Then \(after.ico) \(after.label)")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(14)
    }

    /// Only an honestly tickable task gets a button. A journal, a number, a
    /// field entry — things a checkbox would fake — get none, by design.
    @ViewBuilder private func doneButton(_ s: DayAttributes.ContentState) -> some View {
        if let n = s.next, n.tickable {
            Button(intent: TickDayTaskIntent(key: n.key)) {
                Label("Done", systemImage: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color(red: 0.55, green: 0.75, blue: 0.5).opacity(0.25),
                                in: Capsule())
                    .overlay(Capsule().stroke(Color(red: 0.55, green: 0.75, blue: 0.5), lineWidth: 1))
            }
            .buttonStyle(.plain).tint(.white)
        }
    }

    @ViewBuilder private func bar(_ s: DayAttributes.ContentState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12)).frame(height: 5)
                    Capsule().fill(Color(red: 0.55, green: 0.75, blue: 0.5))
                        .frame(width: max(5, g.size.width * s.progress), height: 5)
                }
            }.frame(height: 5)
            Text("\(s.doneN) of \(s.total) today")
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }
    }
}
