import SwiftUI

struct TodayView: View {
    @EnvironmentObject var engine: WorkoutEngine
    @State private var showSession = false

    private var todayDay: PlannedDay? {
        Split.day(forWeekday: DateKey.weekdayMonFirst(), in: engine.plan)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    hero
                    HealthCard()
                    weekStrip
                    blockCard
                }
                .padding(16)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(greeting)
            .navigationBarTitleDisplayMode(.large)
            .fullScreenCover(isPresented: $showSession) {
                if let d = todayDay { SessionView(day: d) }
            }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case ..<5:   return "Still up"
        case ..<12:  return "Morning"
        case ..<17:  return "Afternoon"
        default:     return "Evening"
        }
    }

    @ViewBuilder private var hero: some View {
        if let day = todayDay {
            let logged = engine.session(for: day.id)?.loggedCount ?? 0
            VStack(alignment: .leading, spacing: 6) {
                Text("TODAY · \(Date().formatted(.dateTime.weekday(.wide)).uppercased())")
                    .font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.dim)
                Text(day.name)
                    .font(.system(size: 36, weight: .heavy, design: .default))
                Text(day.focus).font(.system(size: 14)).foregroundStyle(Theme.dim)

                HStack(spacing: 20) {
                    stat("\(day.exercises.count)", "exercises")
                    stat("\(day.totalSets)", "sets")
                    stat("~\(day.minutes)", "minutes")
                    if logged > 0 { stat("\(logged)/\(day.totalSets)", "logged", color: Theme.ok) }
                }
                .padding(.top, 10)

                Button {
                    showSession = true
                } label: {
                    Text(logged > 0 ? "Continue session" : "Start session")
                        .font(.system(size: 16, weight: .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(Theme.accent(day.kind), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .foregroundStyle(.white)
                }
                .padding(.top, 14)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [Theme.accent(day.kind).opacity(0.22), Theme.card],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.line, lineWidth: 1))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("TODAY").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.dim)
                Text("Rest").font(.system(size: 36, weight: .heavy))
                Text("Growth happens now, not in the gym. Creatine, protein, sleep.")
                    .font(.system(size: 14)).foregroundStyle(Theme.dim)
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).ppCard()
        }
    }

    private func stat(_ v: String, _ l: String, color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.system(size: 17, weight: .bold)).foregroundStyle(color)
            Text(l.uppercased()).font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.dimmer)
        }
    }

    private var weekStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("THIS WEEK").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.dimmer)
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { wd in
                    let d = Split.day(forWeekday: wd, in: engine.plan)
                    VStack(spacing: 4) {
                        Text(Self.dayLabels[wd - 1])
                            .font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.dimmer)
                        Text(d?.name.replacingOccurrences(of: " ", with: "") ?? "Rest")
                            .font(.system(size: 11, weight: d == nil ? .medium : .bold))
                            .foregroundStyle(d == nil ? Theme.dimmer : Theme.accent(d!.kind))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(wd == DateKey.weekdayMonFirst() ? Theme.dim : Theme.line, lineWidth: 1))
                }
            }
        }
    }

    static let dayLabels = ["Mon","Tue","Wed","Thu","Fri","Sat","Sun"]

    private var blockCard: some View {
        let b = engine.block
        return VStack(alignment: .leading, spacing: 10) {
            Text("CURRENT BLOCK").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.dimmer)
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Theme.line, lineWidth: 6).frame(width: 70, height: 70)
                    Circle()
                        .trim(from: 0, to: min(1, Double(b.daysLive()) / Double(SplitData.blockWeeks * 7)))
                        .stroke(b.isRotationDue() ? Color.orange : Theme.push,
                                style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90)).frame(width: 70, height: 70)
                    VStack(spacing: 0) {
                        Text("\(b.daysLive())").font(.system(size: 20, weight: .heavy))
                        Text("DAYS").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.dimmer)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Block \(b.cycle + 1)\(b.cycle == 0 ? " · original" : "")")
                        .font(.system(size: 16, weight: .bold))
                    Text(blockPhrase(b)).font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
                Spacer()
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).ppCard()
        }
    }

    private func blockPhrase(_ b: WorkoutCore.Block) -> String {
        let total = SplitData.blockWeeks * 7
        if b.daysLive() == 0 { return "Live since today. Week 1 of \(SplitData.blockWeeks)." }
        if b.isRotationDue() { return "\(b.daysLive()) days in — the block is done. Time to rotate." }
        return "\(b.daysLive()) days in. Week \(b.daysLive() / 7 + 1) of \(SplitData.blockWeeks) · \(total - b.daysLive()) days to rotation."
    }
}
