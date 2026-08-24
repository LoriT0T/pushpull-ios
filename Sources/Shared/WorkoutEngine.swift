import Foundation
import Combine
import ActivityKit

/// Observable wrapper around `WorkoutCore`. It owns three things the core does not:
/// persistence, the Live Activity mirror, and SwiftUI change notification.
/// All workout logic lives in the core, which is covered by `swift run CoreChecks`.
///
/// Compiled into both the app and the widget extension, but only ever *run* by the
/// app: when a Lock Screen button is tapped iOS launches the app in the background
/// to perform the intent. That can be a cold start, so `init` rehydrates from disk.
@MainActor
public final class WorkoutEngine: ObservableObject {

    public static let shared = WorkoutEngine()

    @Published public private(set) var core: WorkoutCore

    private var activity: Activity<WorkoutAttributes>?

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pushpull.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode(WorkoutCore.self, from: data) {
            core = decoded
        } else {
            core = WorkoutCore()
        }
        // reattach to a Live Activity that outlived the process
        activity = Activity<WorkoutAttributes>.activities.first
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(core) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }

    /// Every mutation goes through here: change the core, save, mirror to the Lock Screen.
    private func mutate(_ body: (inout WorkoutCore) -> Void) {
        body(&core)
        persist()
        updateActivity()
    }

    // MARK: Read-through

    public var block: WorkoutCore.Block { core.block }
    public var plan: [PlannedDay] { core.plan }
    public var session: WorkoutSession? { core.session }
    public var day: PlannedDay? { core.day }
    public var currentExercise: PlannedExercise? { core.currentExercise }
    public var exerciseIndex: Int { core.exerciseIndex }
    public var setIndex: Int { core.setIndex }
    public var restEndsAt: Date? { core.restEndsAt }
    public var isActivityRunning: Bool { activity != nil }

    public func lastWeight(for exerciseID: String, set: Int) -> Double? {
        core.lastWeight(for: exerciseID, set: set)
    }
    public func session(for dayID: String, on date: String = DateKey.string()) -> WorkoutSession? {
        core.sessions[WorkoutCore.sessionID(dayID, date: date)]
    }
    public func allSessions() -> [WorkoutSession] {
        core.sessions.values.sorted { $0.date > $1.date }
    }

    // MARK: Commands

    public func start(day: PlannedDay) {
        mutate { $0.start(day: day) }
        startActivity()
    }

    public func finish() {
        defer { NotificationCenter.default.post(name: .init("pp.workout.ended"), object: nil) }
        mutate { $0.finish() }
        endActivity()
    }

    public func logCurrentSet(weight: Double? = nil, reps: Int? = nil, rir: Int? = nil) {
        /* The lock-screen steppers, if touched, are the numbers meant. */
        let w = weight ?? pendingWeight
        let r = reps ?? pendingReps
        pendingWeight = nil; pendingReps = nil
        mutate { $0.logCurrentSet(weight: w, reps: r, rir: rir) }
    }

    /* ── the lock-screen steppers ──
       Transient by design: they exist between "I picked up a different weight"
       and "logged", and never outlive the set. Seeded lazily from last time's
       weight and the target's top rep, so the first tap already shows a
       sensible number rather than zero. */
    public private(set) var pendingWeight: Double?
    public private(set) var pendingReps: Int?

    public func adjustWeight(_ delta: Double) {
        let base = pendingWeight
            ?? core.currentExercise.flatMap { core.lastWeight(for: $0.exerciseID, set: core.setIndex) }
            ?? 20
        pendingWeight = max(0, base + delta)
        updateActivity()
        objectWillChange.send()
    }
    public func adjustReps(_ delta: Int) {
        let base = pendingReps
            ?? core.currentExercise.map { $0.sets[min(core.setIndex, $0.sets.count - 1)].reps.topRep }
            ?? 8
        pendingReps = max(0, base + delta)
        updateActivity()
        objectWillChange.send()
    }

    public func skipCurrentSet() {
        pendingWeight = nil; pendingReps = nil
        mutate { _ = $0.skipCurrentSet() }
    }
    public func undoLastSet()      { mutate { $0.undoLastSet() } }
    public func untick(exerciseID: String, set: Int) {
        mutate { $0.untick(exerciseID: exerciseID, set: set) }
    }
    public func nextExercise()     { mutate { $0.nextExercise() } }
    public func previousExercise() { mutate { $0.previousExercise() } }
    public func skipRest()         { mutate { $0.skipRest() } }
    public func addRest(_ s: Int)  { mutate { $0.addRest(s) } }
    public func jump(to i: Int, set: Int = 0) { mutate { $0.jump(to: i, set: set) } }

    public func setValue(weight: Double?, reps: Int?, rir: Int?, exerciseID: String, set: Int) {
        mutate { $0.setValue(weight: weight, reps: reps, rir: rir,
                             exerciseID: exerciseID, set: set) }
    }

    public func rotateSplit() { mutate { $0.rotateSplit() } }

    // MARK: Live Activity

    private func contentState() -> WorkoutAttributes.ContentState? {
        guard let day = core.day, let s = core.session, let ex = core.currentExercise else { return nil }
        let target = ex.sets[min(core.setIndex, ex.sets.count - 1)]
        return .init(
            exerciseName: ex.exercise.name,
            imageName: ex.exercise.image,
            exerciseIndex: core.exerciseIndex,
            totalExercises: day.exercises.count,
            setIndex: core.setIndex,
            totalSets: ex.sets.count,
            targetReps: target.reps,
            targetRIR: target.rir,
            perSide: ex.perSide,
            lastWeight: core.lastWeight(for: ex.exerciseID, set: core.setIndex),
            restEndsAt: core.restEndsAt,
            restDuration: ex.rest,
            supersetNext: ex.supersetInto.flatMap { SplitData.library[$0]?.name },
            doneSets: s.loggedCount,
            totalWorkoutSets: day.totalSets,
            isFinished: s.loggedCount >= day.totalSets,
            pendingWeight: pendingWeight,
            pendingReps: pendingReps
        )
    }

    public func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let day = core.day, let s = core.session, let state = contentState() else { return }
        endActivity()
        let attrs = WorkoutAttributes(dayName: day.name, dayID: day.id,
                                      kind: day.kind, sessionID: s.id)
        do {
            activity = try Activity.request(attributes: attrs,
                                            content: .init(state: state, staleDate: nil),
                                            pushType: nil)
        } catch {
            print("Live Activity failed to start: \(error)")
        }
    }

    public func updateActivity() {
        guard let activity, let state = contentState() else { return }
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    public func endActivity() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
