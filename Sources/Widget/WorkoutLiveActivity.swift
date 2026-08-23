import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents
import UIKit

// MARK: - Palette (mirrors the web app)

enum PP {
    static let bg      = Color(red: 0.043, green: 0.047, blue: 0.055)
    static let card    = Color(red: 0.11,  green: 0.12,  blue: 0.145)
    static let push    = Color(red: 1.0,   green: 0.30,  blue: 0.18)
    static let pull    = Color(red: 0.24,  green: 0.55,  blue: 1.0)
    static let ok      = Color(red: 0.18,  green: 0.80,  blue: 0.44)
    static let dim     = Color.white.opacity(0.55)
    static let dimmer  = Color.white.opacity(0.35)

    static func accent(_ kind: String) -> Color { kind == "pull" ? pull : push }
}

// MARK: - Shared pieces

struct ExerciseThumb: View {
    let imageName: String?
    var size: CGFloat = 46

    /// Live Activities refuse to start if an image asset is larger than the
    /// presentation, and the extension has a tight memory budget — so prefer the
    /// 180px thumbnail and only fall back to the full-size art.
    private var asset: String? {
        guard let imageName else { return nil }
        if UIImage(named: imageName + "-thumb") != nil { return imageName + "-thumb" }
        return UIImage(named: imageName) != nil ? imageName : nil
    }

    var body: some View {
        Group {
            if let asset {
                Image(asset)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.system(size: size * 0.42))
                        .foregroundStyle(PP.dim)
                }
            }
        }
        .frame(width: size, height: size)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// Live countdown that ticks on its own — no pushes, no app wake-ups.
struct RestCountdown: View {
    let endsAt: Date
    var font: Font = .system(size: 30, weight: .bold, design: .rounded)

    var body: some View {
        Text(timerInterval: Date()...endsAt, countsDown: true)
            .font(font)
            .monospacedDigit()
            .foregroundStyle(.white)
    }
}

struct SetProgressBar: View {
    let done: Int
    let total: Int
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(done >= total ? PP.ok : tint)
                    .frame(width: total == 0 ? 0 : geo.size.width * min(1, Double(done) / Double(total)))
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Lock Screen

struct LockScreenView: View {
    let context: ActivityViewContext<WorkoutAttributes>
    var state: WorkoutAttributes.ContentState { context.state }
    var tint: Color { PP.accent(context.attributes.kind) }

    var body: some View {
        VStack(spacing: 11) {
            HStack(alignment: .top, spacing: 11) {
                ExerciseThumb(imageName: state.imageName, size: 50)

                VStack(alignment: .leading, spacing: 3) {
                    Text(state.exerciseName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if state.isFinished {
                        Text("Every set logged — finish up")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(PP.ok)
                    } else {
                        HStack(spacing: 6) {
                            Text(state.setLabel)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(tint)
                            Text("·").foregroundStyle(PP.dimmer)
                            Text(state.prescription)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(PP.dim)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }

                    if let w = state.lastWeight, !state.isFinished {
                        Text("last \(Self.weight(w)) kg")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(PP.dimmer)
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(context.attributes.dayName.uppercased())
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(tint)
                    Text("\(state.doneSets)/\(state.totalWorkoutSets)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(PP.dim)
                        .monospacedDigit()
                }
            }

            SetProgressBar(done: state.doneSets, total: state.totalWorkoutSets, tint: tint)

            if state.isResting, let end = state.restEndsAt {
                restRow(end: end)
            } else {
                numbersRow
                actionRow
            }
        }
        .padding(14)
        .activityBackgroundTint(PP.bg)
        .activitySystemActionForegroundColor(.white)
    }

    private func restRow(end: Date) -> some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 1) {
                Text("REST")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(PP.dimmer)
                RestCountdown(endsAt: end)
            }
            Spacer(minLength: 6)
            PillButton(intent: AddRestIntent(), label: "+30s", tint: .white.opacity(0.13))
            PillButton(intent: SkipRestIntent(), label: "Skip", tint: tint)
        }
    }

    /* ── the numbers row ──
       The lock screen has no keyboard, so this is the honest ceiling: steppers
       seeded from what is already known — last time's weight, the target's top
       rep — nudged in fixed steps, committed by the log button through the
       same call as in-app. What shows here is exactly what gets stored. */
    private var numbersRow: some View {
        HStack(spacing: 8) {
            stepperCluster(
                down: AnyView(StepButton(intent: WeightDownIntent(), label: "−2.5")),
                value: Self.weight(state.pendingWeight ?? state.lastWeight ?? 20) + " kg",
                up: AnyView(StepButton(intent: WeightUpIntent(), label: "+2.5")),
                changed: state.pendingWeight != nil)
            stepperCluster(
                down: AnyView(StepButton(intent: RepsDownIntent(), label: "−1")),
                value: "\(state.pendingReps ?? state.targetReps.topRep) reps",
                up: AnyView(StepButton(intent: RepsUpIntent(), label: "+1")),
                changed: state.pendingReps != nil)
        }
    }

    private func stepperCluster(down: AnyView, value: String, up: AnyView, changed: Bool) -> some View {
        HStack(spacing: 0) {
            down
            Text(value)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(changed ? tint : .white)
                .frame(maxWidth: .infinity)
                .lineLimit(1).minimumScaleFactor(0.7)
            up
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var actionRow: some View {
        HStack(spacing: 9) {
            Button(intent: LogSetIntent()) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .heavy))
                    Text(state.isFinished ? "Log extra set" : "Set \(state.setIndex + 1) done")
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(PP.ok, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .foregroundStyle(Color.black.opacity(0.85))
            }
            .buttonStyle(.plain)

            if let next = state.supersetNext {
                Button(intent: NextExerciseIntent()) {
                    HStack(spacing: 5) {
                        Image(systemName: "bolt.fill").font(.system(size: 12, weight: .bold))
                        Text(next).font(.system(size: 12, weight: .bold)).lineLimit(1)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 11)
                    .background(tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .foregroundStyle(tint)
                }
                .buttonStyle(.plain)
            } else {
                IconButton(intent: PreviousExerciseIntent(), system: "chevron.backward",
                           enabled: state.exerciseIndex > 0)
                IconButton(intent: NextExerciseIntent(), system: "chevron.forward",
                           enabled: state.exerciseIndex + 1 < state.totalExercises)
            }
        }
    }

    static func weight(_ w: Double) -> String {
        w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w)
    }
}

struct StepButton<I: AppIntent>: View {
    let intent: I
    let label: String
    var body: some View {
        Button(intent: intent) {
            Text(label)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 40, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PillButton<I: AppIntent>: View {
    let intent: I
    let label: String
    let tint: Color

    var body: some View {
        Button(intent: intent) {
            Text(label)
                .font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}

struct IconButton<I: AppIntent>: View {
    let intent: I
    let system: String
    var enabled: Bool = true

    var body: some View {
        Button(intent: intent) {
            Image(systemName: system)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 42, height: 42)
                .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .foregroundStyle(enabled ? .white : PP.dimmer)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - Widget

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutAttributes.self) { context in
            LockScreenView(context: context)

        } dynamicIsland: { context in
            let state = context.state
            let tint = PP.accent(context.attributes.kind)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ExerciseThumb(imageName: state.imageName, size: 42)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.attributes.dayName.uppercased())
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(tint)
                        Text("\(state.doneSets)/\(state.totalWorkoutSets)")
                            .font(.system(size: 15, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.exerciseName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Text(state.isFinished ? "All sets logged"
                                              : "\(state.setLabel) · \(state.prescription)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PP.dim)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if state.isResting, let end = state.restEndsAt {
                        HStack(spacing: 9) {
                            RestCountdown(endsAt: end, font: .system(size: 24, weight: .bold, design: .rounded))
                            Spacer(minLength: 4)
                            PillButton(intent: AddRestIntent(), label: "+30s", tint: .white.opacity(0.13))
                            PillButton(intent: SkipRestIntent(), label: "Skip", tint: tint)
                        }
                    } else {
                        HStack(spacing: 9) {
                            Button(intent: LogSetIntent()) {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy))
                                    Text("Set done").font(.system(size: 14, weight: .bold))
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(PP.ok, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(Color.black.opacity(0.85))
                            }
                            .buttonStyle(.plain)

                            IconButton(intent: NextExerciseIntent(), system: "chevron.forward",
                                       enabled: state.exerciseIndex + 1 < state.totalExercises)
                        }
                    }
                }
            } compactLeading: {
                if state.isResting {
                    Image(systemName: "timer").foregroundStyle(tint)
                } else {
                    Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(tint)
                }
            } compactTrailing: {
                if state.isResting, let end = state.restEndsAt {
                    Text(timerInterval: Date()...end, countsDown: true)
                        .monospacedDigit()
                        .frame(maxWidth: 44)
                        .foregroundStyle(tint)
                } else {
                    Text("\(state.setIndex + 1)/\(state.totalSets)")
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                }
            } minimal: {
                if state.isResting, let end = state.restEndsAt {
                    Text(timerInterval: Date()...end, countsDown: true)
                        .monospacedDigit().frame(maxWidth: 34)
                        .foregroundStyle(tint)
                } else {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .foregroundStyle(tint)
                }
            }
            .keylineTint(tint)
        }
    }
}

@main
struct PushPullWidgetBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 17.0, *) {
            WorkoutLiveActivity()
            DayLiveActivity()
        }
    }
}
