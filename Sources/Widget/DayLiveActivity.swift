import SwiftUI
import WidgetKit
import ActivityKit

/// The day on the Lock Screen: what is next, when, and how far through you are.
/// One glance, no unlock — the whole point of merging six apps into one queue.
struct DayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DayAttributes.self) { context in
            lockScreen(context.state)
                .activityBackgroundTint(Color(red: 0.05, green: 0.055, blue: 0.07))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.nextIco).font(.system(size: 28))
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.nextLabel)
                            .font(.system(size: 15, weight: .bold)).lineLimit(1)
                        Text(context.state.nextApp)
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let at = context.state.nextAt {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(at, style: .time).font(.system(size: 14, weight: .heavy))
                            Text(at, style: .relative).font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }.padding(.trailing, 6)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    bar(context.state).padding(.horizontal, 6)
                }
            } compactLeading: {
                Text(context.state.nextIco).font(.system(size: 15))
            } compactTrailing: {
                if let at = context.state.nextAt {
                    Text(at, style: .time).font(.system(size: 12, weight: .bold))
                } else {
                    Text("\(context.state.doneN)/\(context.state.total)")
                        .font(.system(size: 12, weight: .bold))
                }
            } minimal: {
                Text(context.state.nextIco).font(.system(size: 14))
            }
        }
    }

    @ViewBuilder private func lockScreen(_ s: DayAttributes.ContentState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(s.nextIco).font(.system(size: 30))
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.allDone ? "The day is closed" : s.nextLabel)
                        .font(.system(size: 17, weight: .heavy)).lineLimit(1)
                    Text(s.allDone ? "Everything ticked." : s.nextApp)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                if let at = s.nextAt {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(at, style: .time).font(.system(size: 19, weight: .heavy))
                        Text(at, style: .relative).font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            bar(s)
            if let after = s.afterLabel {
                Text("Then \(after)")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(14)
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
