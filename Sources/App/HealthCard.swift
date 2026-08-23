import SwiftUI

/// "From your watch" — the day as the sensors saw it, next to the day as
/// planned. Numbers only; the app never grades sleep or steps, because a
/// grade you did not ask for is a nag.
struct HealthCard: View {
    @ObservedObject var health = Health.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FROM YOUR WATCH")
                .font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.dimmer)

            if !Health.available {
                Text("No Health data on this device.")
                    .font(.system(size: 13)).foregroundStyle(Theme.dim)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).ppCard()
            } else if !health.authorized {
                Button {
                    Task { await health.requestAuthorization() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.text.square.fill")
                            .font(.system(size: 22)).foregroundStyle(.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Connect Apple Health")
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                            Text("Sleep, workouts and heart data, read straight from the watch. Read-only — this app never writes to Health.")
                                .font(.system(size: 12)).foregroundStyle(Theme.dim)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.dimmer)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).ppCard()
                }
            } else if let s = health.summary {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 0) {
                        if let end = s.sleepEnd, let h = s.sleepHours {
                            metric(end.formatted(date: .omitted, time: .shortened), "WOKE")
                            metric(String(format: "%.1fh", h), "SLEPT")
                        } else {
                            metric("—", "SLEEP")
                        }
                        if let r = s.restingHR { metric("\(Int(r))", "RHR") }
                        if let v = s.hrvMs { metric("\(Int(v))", "HRV") }
                        if let st = s.steps { metric(st.formatted(), "STEPS") }
                    }
                    if !s.workouts.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(s.workouts) { w in
                                HStack(spacing: 8) {
                                    Circle().fill(w.aerobic ? Theme.ok : Theme.push)
                                        .frame(width: 6, height: 6)
                                    Text(w.kind).font(.system(size: 13, weight: .semibold))
                                    Text("\(w.minutes) min\(w.avgHR.map { String(format: " · %.0f bpm", $0) } ?? "")")
                                        .font(.system(size: 12)).foregroundStyle(Theme.dim)
                                    Spacer()
                                    Text(w.start.formatted(date: .omitted, time: .shortened))
                                        .font(.system(size: 11)).foregroundStyle(Theme.dimmer)
                                }
                            }
                        }
                    }
                    if let v = s.vo2max {
                        Text(String(format: "VO₂max %.1f — the number the intervals exist to move.", v))
                            .font(.system(size: 11)).foregroundStyle(Theme.dimmer)
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).ppCard()
            } else {
                ProgressView().padding(16).frame(maxWidth: .infinity).ppCard()
            }
        }
        .task {
            // Already authorised on a previous run? A request with nothing new to
            // grant resolves silently, so this is safe to call every launch.
            if Health.available { await health.requestAuthorization() }
        }
    }

    private func metric(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.system(size: 17, weight: .bold))
            Text(l).font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.dimmer)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
