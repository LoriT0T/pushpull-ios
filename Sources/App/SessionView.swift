import SwiftUI
import ActivityKit

struct SessionView: View {
    let day: PlannedDay
    @EnvironmentObject var engine: WorkoutEngine
    @Environment(\.dismiss) private var dismiss
    @State private var now = Date()

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 12) {
                        header
                        ForEach(Array(day.exercises.enumerated()), id: \.element.exerciseID) { i, ex in
                            ExerciseCard(index: i, ex: ex, day: day)
                                .id(i)
                        }
                        finishButton
                    }
                    .padding(16)
                }
                .onChange(of: engine.exerciseIndex) { _, i in
                    withAnimation { proxy.scrollTo(i, anchor: .top) }
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(day.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }.foregroundStyle(Theme.dim)
                }
            }
            .safeAreaInset(edge: .bottom) { restBar }
        }
        .onAppear {
            if engine.session?.dayID != day.id { engine.start(day: day) }
            /* An app relaunch mid-session used to leave the lock screen bare:
               the activity only ever started with the session, and a continued
               session never re-asked. If the session is live and no card
               exists, revive it. */
            else if !engine.isActivityRunning { engine.startActivity() }
        }
        .onReceive(tick) { now = $0 }
    }

    private var logged: Int { engine.session?.loggedCount ?? 0 }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("\(logged) of \(day.totalSets) sets logged")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                if engine.isActivityRunning {
                    Label("Live", systemImage: "bolt.fill")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(Theme.ok)
                }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    Capsule().fill(logged >= day.totalSets ? Theme.ok : Theme.accent(day.kind))
                        .frame(width: g.size.width * min(1, Double(logged) / Double(day.totalSets)))
                }
            }
            .frame(height: 6)
            Text("Lock the phone — the Lock Screen card tracks every set from here.")
                .font(.system(size: 11)).foregroundStyle(Theme.dimmer)
        }
        .padding(15).ppCard()
    }

    @ViewBuilder private var restBar: some View {
        if let end = engine.restEndsAt, end > now {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("REST").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.dimmer)
                    Text(timerString(to: end))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                Spacer()
                Button("+30s") { engine.addRest(30) }
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.card2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Button("Skip") { engine.skipRest() }
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.accent(day.kind), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(13)
            .background(Theme.card2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line, lineWidth: 1))
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
    }

    private func timerString(to end: Date) -> String {
        let s = max(0, Int(end.timeIntervalSince(now)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private var finishButton: some View {
        Button {
            engine.finish()
            dismiss()
        } label: {
            Text(logged > 0 ? "Finish session" : "Mark as done")
                .font(.system(size: 16, weight: .bold))
                .frame(maxWidth: .infinity).padding(.vertical, 15)
                .background(logged > 0 ? Theme.ok : Theme.card2,
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .foregroundStyle(logged > 0 ? Color.black.opacity(0.85) : .white)
        }
        .padding(.top, 4)
    }
}

// MARK: - One exercise

struct ExerciseCard: View {
    let index: Int
    let ex: PlannedExercise
    let day: PlannedDay
    @EnvironmentObject var engine: WorkoutEngine

    private var rows: [LoggedSet] { engine.session?.sets[ex.exerciseID] ?? [] }
    private var isCurrent: Bool { engine.exerciseIndex == index }
    private var allDone: Bool { !rows.isEmpty && rows.allSatisfy(\.done) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { engine.jump(to: index) } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(allDone ? Theme.ok.opacity(0.18) : Theme.card2)
                            .frame(width: 26, height: 26)
                        if allDone {
                            Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy))
                                .foregroundStyle(Theme.ok)
                        } else {
                            Text("\(index + 1)").font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.dim)
                        }
                    }
                    thumb
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ex.exercise.name).font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white).multilineTextAlignment(.leading)
                        Text(prescription).font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 4) {
                        ForEach(rows.indices, id: \.self) { i in
                            Circle().fill(rows[i].done ? Theme.ok : Theme.line)
                                .frame(width: 7, height: 7)
                        }
                    }
                }
                .padding(14)
            }
            .buttonStyle(.plain)

            if isCurrent {
                VStack(spacing: 10) {
                    Divider().overlay(Theme.line)
                    if let img = ex.exercise.image {
                        Image(img).resizable().aspectRatio(contentMode: .fit)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    Text(ex.exercise.cue)
                        .font(.system(size: 13)).foregroundStyle(Theme.dim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 11)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Theme.push.opacity(0.6)).frame(width: 2)
                        }
                    ForEach(ex.sets.indices, id: \.self) { i in
                        SetRow(ex: ex, setIndex: i, isNext: engine.setIndex == i)
                    }
                    if let next = ex.supersetInto, let n = SplitData.library[next] {
                        Label("No rest — straight into \(n.name)", systemImage: "bolt.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.push)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(9)
                            .background(Theme.push.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        Text("\(ex.rest)s rest between sets\(ex.perSide ? " · reps are per side" : "")")
                            .font(.system(size: 12)).foregroundStyle(Theme.dimmer)
                    }
                    /* The honest out, where the fatigue actually happens. Marks
                       the current set let-go — never done — and moves on with
                       no rest timer: rest is for a muscle that just worked. */
                    if isCurrent {
                        Button {
                            engine.skipCurrentSet()
                        } label: {
                            Label("Too fatigued — skip set \(engine.setIndex + 1)",
                                  systemImage: "arrow.forward.to.line")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.dim)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(Theme.card2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .padding([.horizontal, .bottom], 14)
            }
        }
        .ppCard()
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(isCurrent ? Theme.accent(day.kind).opacity(0.55) : .clear, lineWidth: 1.5))
    }

    @ViewBuilder private var thumb: some View {
        if let img = ex.exercise.image {
            Image(img).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 54, height: 42).background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.card2).frame(width: 54, height: 42)
                .overlay(Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(Theme.dimmer))
        }
    }

    private var prescription: String {
        // stable dedupe — a Set would scramble the order of "6 / 5-6"
        var seen: [String] = []
        for r in ex.sets.map(\.reps) where !seen.contains(r) { seen.append(r) }
        let reps = seen.joined(separator: " / ")
        let rir = Set(ex.sets.map(\.rir)).sorted(by: >).map(String.init).joined(separator: "–")
        return "\(ex.sets.count) × \(reps) @ \(rir) RIR · \(ex.rest == 0 ? "superset" : "\(ex.rest)s rest")"
    }
}

// MARK: - One set

struct SetRow: View {
    let ex: PlannedExercise
    let setIndex: Int
    let isNext: Bool
    @EnvironmentObject var engine: WorkoutEngine

    @State private var weight = ""
    @State private var reps = ""
    @State private var rir = ""

    private var row: LoggedSet? { engine.session?.sets[ex.exerciseID]?[safe: setIndex] }
    private var target: SetTarget { ex.sets[setIndex] }
    private var done: Bool { row?.done ?? false }
    /// Let go on purpose — shown, not hidden: a skipped set that looks merely
    /// unticked would read as "forgot", and the session should tell the truth.
    private var skipped: Bool { row?.skipped == true && !done }

    var body: some View {
        HStack(spacing: 7) {
            VStack(spacing: 0) {
                Text("\(setIndex + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dim)
                Text(target.reps).font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.dimmer)
            }
            .frame(width: 28)

            field($weight, placeholder: engine.lastWeight(for: ex.exerciseID, set: setIndex).map(fmtWeight) ?? "kg")
            field($reps, placeholder: target.reps)
            field($rir, placeholder: "\(target.rir)")

            Button {
                if done {
                    engine.untick(exerciseID: ex.exerciseID, set: setIndex)
                } else {
                    engine.logCurrentSet(weight: Double(weight), reps: Int(reps), rir: Int(rir))
                }
            } label: {
                Image(systemName: skipped ? "arrow.forward.to.line" : "checkmark")
                    .font(.system(size: 15, weight: .heavy))
                    .frame(width: 46, height: 42)
                    .background(done ? Theme.ok
                                : skipped ? Color.orange.opacity(0.18)
                                : Theme.card2,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(done ? Color.black.opacity(0.85)
                                     : skipped ? Color.orange : Theme.dimmer)
            }
            .buttonStyle(.plain)
        }
        .opacity(done ? 0.72 : 1)
        .onAppear {
            if let r = row {
                weight = r.weight.map(fmtWeight) ?? ""
                reps = r.reps.map(String.init) ?? ""
                rir = r.rir.map(String.init) ?? ""
            }
        }
    }

    private func field(_ text: Binding<String>, placeholder: String) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .font(.system(size: 15, weight: .semibold))
            .frame(height: 42).frame(maxWidth: .infinity)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
