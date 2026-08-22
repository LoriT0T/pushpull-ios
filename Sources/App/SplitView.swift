import SwiftUI

struct SplitView: View {
    @EnvironmentObject var engine: WorkoutEngine
    @State private var expanded: String?
    @State private var confirmRotate = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    principles
                    ForEach(engine.plan) { day in
                        dayCard(day)
                    }
                    rotateSection
                }
                .padding(16)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("The split")
            .alert("Rotate to block \(engine.block.cycle + 2)?", isPresented: $confirmRotate) {
                Button("Not yet", role: .cancel) {}
                Button("Rotate now") { engine.rotateSplit() }
            } message: {
                Text("Same structure, same sets, reps, RIR and rest — every movement pattern swaps to a different exercise. Your logged history stays exactly where it is, and the timer resets to day 0.")
            }
        }
        .onAppear { if expanded == nil { expanded = engine.plan.first?.id } }
    }

    private var principles: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Self.lines, id: \.self) { line in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(Theme.push).frame(width: 5, height: 5).padding(.top, 7)
                    Text(line).font(.system(size: 13.5)).foregroundStyle(Theme.dim)
                }
            }
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading).ppCard()
    }

    static let lines = [
        "Every muscle gets hit twice a week — and taken to its limit each time.",
        "The second session of the week attacks the same muscle from a different angle.",
        "Compounds first, heavy and low-rep. Isolation last, close to failure.",
        "Recover hard. Creatine daily. 130 g of protein.",
        "Carbs and caffeine one hour before. Gatorade in hand during."
    ]

    private func dayCard(_ day: PlannedDay) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    expanded = expanded == day.id ? nil : day.id
                }
            } label: {
                HStack(spacing: 11) {
                    Text(day.kind.uppercased())
                        .font(.system(size: 10, weight: .heavy))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.accent(day.kind).opacity(0.18),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .foregroundStyle(Theme.accent(day.kind))
                    Text(day.name).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    Text("~\(day.minutes) min").font(.system(size: 12)).foregroundStyle(Theme.dimmer)
                    Image(systemName: expanded == day.id ? "chevron.down" : "chevron.right")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dimmer)
                }
                .padding(14)
            }
            .buttonStyle(.plain)

            if expanded == day.id {
                VStack(spacing: 0) {
                    Text(day.focus).font(.system(size: 12.5)).foregroundStyle(Theme.dimmer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.bottom, 8)
                    ForEach(day.exercises) { ex in
                        HStack(spacing: 11) {
                            if let img = ex.exercise.image {
                                Image(img).resizable().aspectRatio(contentMode: .fill)
                                    .frame(width: 44, height: 34).background(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            } else {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Theme.card2).frame(width: 44, height: 34)
                                    .overlay(Image(systemName: "plus").font(.system(size: 11))
                                        .foregroundStyle(Theme.dimmer))
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ex.exercise.name).font(.system(size: 13.5, weight: .semibold))
                                Text(ex.exercise.tags.prefix(2).joined(separator: " · "))
                                    .font(.system(size: 11.5)).foregroundStyle(Theme.dimmer)
                            }
                            Spacer(minLength: 4)
                            Text(ex.rest == 0 ? "superset" : "\(ex.rest)s")
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.dimmer)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 6)
                    }
                }
                .padding(.bottom, 10)
            }
        }
        .ppCard()
    }

    private var rotateSection: some View {
        let b = engine.block
        return VStack(spacing: 10) {
            Button { confirmRotate = true } label: {
                Label("Generate new split", systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(size: 16, weight: .bold))
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(b.isRotationDue() ? Theme.push : Theme.card2,
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .foregroundStyle(.white)
            }
            Text(b.isRotationDue()
                 ? "You have run this block for \(SplitData.blockWeeks) weeks. Rotating now gives every muscle a new angle."
                 : "Rotate every \(SplitData.blockWeeks) weeks. \(SplitData.blockWeeks * 7 - b.daysLive()) days left on this one.")
                .font(.system(size: 12)).foregroundStyle(Theme.dimmer)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 6)
    }
}

struct HistoryView: View {
    @EnvironmentObject var engine: WorkoutEngine

    private var finished: [WorkoutSession] {
        engine.allSessions().filter { $0.finishedAt != nil }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if finished.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "book.closed").font(.system(size: 34)).foregroundStyle(Theme.dimmer)
                            Text("No finished sessions yet.\nLog your first workout and it lands here.")
                                .font(.system(size: 14)).foregroundStyle(Theme.dimmer)
                                .multilineTextAlignment(.center)
                        }
                        .padding(40).frame(maxWidth: .infinity).ppCard()
                    } else {
                        ForEach(finished) { s in
                            let day = engine.plan.first { $0.id == s.dayID }
                            HStack(spacing: 12) {
                                Text(day?.name.split(separator: " ").last.map(String.init) ?? "?")
                                    .font(.system(size: 15, weight: .heavy))
                                    .frame(width: 44, height: 44)
                                    .background(Theme.card2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .foregroundStyle(Theme.accent(day?.kind ?? "push"))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(day?.name ?? s.dayID).font(.system(size: 14.5, weight: .semibold))
                                    Text("\(s.date) · \(s.loggedCount) sets · \(Int(s.volume)) kg")
                                        .font(.system(size: 12)).foregroundStyle(Theme.dimmer)
                                }
                                Spacer()
                            }
                            .padding(13).ppCard()
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Log")
        }
    }
}
