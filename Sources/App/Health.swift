import Foundation
import HealthKit

/// The watch already knows most of what this app asks you to remember —
/// when you slept, what your heart did, whether you actually trained. This
/// reads it rather than asking twice.
///
/// Read-only on purpose. The app never writes to Health: its own log is its
/// truth for lifting, and a tracker that writes into the store it also reads
/// from is one sync bug away from counting itself.
@MainActor
final class Health: ObservableObject {
    static let shared = Health()

    private let store = HKHealthStore()

    @Published var authorized = false
    @Published var summary: DaySummary?

    struct DaySummary {
        var sleepStart: Date?       // when last night's sleep began
        var sleepEnd: Date?         // this morning's wake — the number Compound anchors on
        var sleepHours: Double?
        var restingHR: Double?
        var hrvMs: Double?
        var steps: Int?
        var workouts: [WorkoutHit]  // today's, from the watch
        var vo2max: Double?
    }
    struct WorkoutHit: Identifiable {
        let id = UUID()
        let kind: String            // "Traditional Strength Training", "Walking", …
        let minutes: Int
        let avgHR: Double?
        let start: Date
        /// Zone-2-ish: a steady aerobic session, not a lift. The label is a guess
        /// from activity type — honest enough for a summary line, not a verdict.
        var aerobic: Bool
    }

    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        var s: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!,
        ]
        for id in [HKQuantityTypeIdentifier.restingHeartRate, .heartRateVariabilitySDNN,
                   .stepCount, .vo2Max, .heartRate] {
            if let t = HKObjectType.quantityType(forIdentifier: id) { s.insert(t) }
        }
        return s
    }

    func requestAuthorization() async {
        guard Self.available else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            authorized = true
            await refresh()
        } catch { authorized = false }
    }

    /// One pass over today (and last night). Called on foreground; cheap enough
    /// to run every time rather than caching and going stale.
    func refresh() async {
        guard Self.available else { return }
        var s = DaySummary(workouts: [])
        let cal = Calendar.current
        let now = Date()
        let dayStart = cal.startOfDay(for: now)

        // ── last night's sleep: the session that ENDS today ──
        if let t = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            let from = cal.date(byAdding: .hour, value: -18, to: dayStart)!
            let samples = await query(t, from: from, to: now)
            let asleep = samples.compactMap { $0 as? HKCategorySample }.filter {
                if #available(iOS 16.0, *) {
                    return HKCategoryValueSleepAnalysis.allAsleepValues
                        .contains(HKCategoryValueSleepAnalysis(rawValue: $0.value) ?? .inBed) == true
                }
                return $0.value != HKCategoryValueSleepAnalysis.inBed.rawValue
            }
            if let first = asleep.map(\.startDate).min(),
               let last  = asleep.map(\.endDate).max(), last > dayStart {
                s.sleepStart = first
                s.sleepEnd = last
                s.sleepHours = asleep.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) } / 3600
            }
        }

        // ── today's workouts, from the watch ──
        let workouts = await query(HKObjectType.workoutType(), from: dayStart, to: now)
        for case let w as HKWorkout in workouts {
            let mins = Int(w.duration / 60)
            guard mins >= 5 else { continue }
            let name = w.workoutActivityType.pp_name
            let aerobic: Bool
            switch w.workoutActivityType {
            case .walking, .cycling, .running, .hiking, .elliptical, .rowing, .swimming: aerobic = true
            default: aerobic = false
            }
            let hr = await averageHR(for: w)
            s.workouts.append(WorkoutHit(kind: name, minutes: mins, avgHR: hr,
                                         start: w.startDate, aerobic: aerobic))
        }

        // ── the numbers ──
        s.restingHR = await latestQuantity(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), since: dayStart)
        s.hrvMs     = await latestQuantity(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), since: cal.date(byAdding: .day, value: -1, to: now)!)
        s.vo2max    = await latestQuantity(.vo2Max, unit: HKUnit(from: "ml/kg*min"), since: cal.date(byAdding: .day, value: -30, to: now)!)
        if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
            s.steps = await withCheckedContinuation { cont in
                let q = HKStatisticsQuery(quantityType: stepType,
                    quantitySamplePredicate: HKQuery.predicateForSamples(withStart: dayStart, end: now),
                    options: .cumulativeSum) { _, stats, _ in
                    cont.resume(returning: stats?.sumQuantity().map { Int($0.doubleValue(for: .count())) })
                }
                store.execute(q)
            }
        }

        summary = s
    }

    // ── plumbing ──
    private func query(_ type: HKSampleType, from: Date, to: Date) async -> [HKSample] {
        await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: type,
                predicate: HKQuery.predicateForSamples(withStart: from, end: to),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, r, _ in
                cont.resume(returning: r ?? [])
            }
            store.execute(q)
        }
    }
    private func latestQuantity(_ id: HKQuantityTypeIdentifier, unit: HKUnit, since: Date) async -> Double? {
        guard let t = HKObjectType.quantityType(forIdentifier: id) else { return nil }
        let samples = await query(t, from: since, to: Date())
        guard let last = samples.compactMap({ $0 as? HKQuantitySample }).last else { return nil }
        return last.quantity.doubleValue(for: unit)
    }
    private func averageHR(for w: HKWorkout) async -> Double? {
        guard let t = HKObjectType.quantityType(forIdentifier: .heartRate) else { return nil }
        return await withCheckedContinuation { cont in
            let q = HKStatisticsQuery(quantityType: t,
                quantitySamplePredicate: HKQuery.predicateForObjects(from: w),
                options: .discreteAverage) { _, stats, _ in
                cont.resume(returning: stats?.averageQuantity()?
                    .doubleValue(for: HKUnit.count().unitDivided(by: .minute())))
            }
            store.execute(q)
        }
    }
}

extension HKWorkoutActivityType {
    var pp_name: String {
        switch self {
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength"
        case .walking:  return "Walk"
        case .running:  return "Run"
        case .cycling:  return "Ride"
        case .swimming: return "Swim"
        case .hiking:   return "Hike"
        case .rowing:   return "Row"
        case .elliptical: return "Elliptical"
        case .highIntensityIntervalTraining: return "Intervals"
        default: return "Workout"
        }
    }
}
