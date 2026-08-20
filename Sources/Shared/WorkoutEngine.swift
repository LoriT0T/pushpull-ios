import Foundation
import Combine
import ActivityKit

/// Owns the live workout: where we are, what has been logged, and the Live Activity
/// that mirrors it on the Lock Screen.
///
/// This type is compiled into both the app and the widget extension. Only the app
/// ever *runs* it — when a Lock Screen button is tapped the system launches the app
/// in the background to perform the intent, which may be a cold start, so all state
/// is rehydrated from disk in `init`.
@MainActor
public final class WorkoutEngine: ObservableObject {

    public static let shared = WorkoutEngine()

    // MARK: Published state

    @Published public private(set) var block: Block
    @Published public private(set) var session: WorkoutSession?
    @Published public private(set) var exerciseIndex: Int = 0
    @Published public private(set) var setIndex: Int = 0
    @Published public private(set) var restEndsAt: Date?

    public var plan: [PlannedDay] { Split.build(cycle: block.cycle) }

    public var day: PlannedDay? {
        guard let session else { return nil }
        return plan.first { $0.id == session.dayID }
    }
    public var currentExercise: PlannedExercise? {
        guard let day, exerciseIndex < day.exercises.count else { return nil }
        return day.exercises[exerciseIndex]
    }

    private var activity: Activity<WorkoutAttributes>?

    // MARK: Persistence

    public struct Block: Codable {
        public var cycle: Int
        public var startedAt: String        // yyyy-MM-dd
        public init(cycle: Int = 0, startedAt: String = DateKey.string()) {
            self.cycle = cycle; self.startedAt = startedAt
        }
        public var daysLive: Int {
            guard let s = DateKey.fmt.date(from: startedAt) else { return 0 }
            return max(0, Calendar.current.dateComponents([.day], from: s, to: Date()).day ?? 0)
        }
        public var isRotationDue: Bool { daysLive >= SplitData.blockWeeks * 7 }
    }

    private struct Disk: Codable {
        var block: Block
        var sessions: [String: WorkoutSession]
        var activeSessionID: String?
        var exerciseIndex: Int
        var setIndex: Int
        var restEndsAt: Date?
        var lastWeights: [String: [Double]]   // exerciseID -> weight per set
    }

    private var sessions: [String: WorkoutSession] = [:]
    private var lastWeights: [String: [Double]] = [:]

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pushpull.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let disk = try? JSONDecoder().decode(Disk.self, from: data) {
            block = disk.block
            sessions = disk.sessions
            lastWeights = disk.lastWeights
            exerciseIndex = disk.exerciseIndex
            setIndex = disk.setIndex
            restEndsAt = disk.restEndsAt
            if let id = disk.activeSessionID { session = disk.sessions[id] }
        } else {
            block = Block()
        }
        // reattach to a Live Activity that survived an app kill
        activity = Activity<WorkoutAttributes>.activities.first
    }

    private func save() {
        let disk = Disk(block: block, sessions: sessions,
                        activeSessionID: session?.id,
                        exerciseIndex: exerciseIndex, setIndex: setIndex,
                        restEndsAt: restEndsAt, lastWeights: lastWeights)
        if let data = try? JSONEncoder().encode(disk) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }

    // MARK: History

    public func allSessions() -> [WorkoutSession] {
        sessions.values.sorted { $0.date > $1.date }
    }
    public func lastWeight(for exerciseID: String, set: Int) -> Double? {
        guard let arr = lastWeights[exerciseID], set < arr.count else { return lastWeights[exerciseID]?.last }
        return arr[set]
    }
    public func session(for dayID: String, on date: String = DateKey.string()) -> WorkoutSession? {
        sessions["\(date)|\(dayID)"]
    }

    // MARK: Session lifecycle

    public func start(day: PlannedDay) {
        let id = "\(DateKey.string())|\(day.id)"
        var s = sessions[id] ?? WorkoutSession(id: id, dayID: day.id, date: DateKey.string(),
                                               cycle: block.cycle, startedAt: Date(), finishedAt: nil)
        for ex in day.exercises where s.sets[ex.exerciseID] == nil {
            s.sets[ex.exerciseID] = ex.sets.map { _ in LoggedSet() }
        }
        if s.startedAt == nil { s.startedAt = Date() }
        sessions[id] = s
        session = s

        // resume at the first unfinished set
        let resume = firstUnfinished(in: s, day: day)
        exerciseIndex = resume.0
        setIndex = resume.1
        restEndsAt = nil
        save()
        startActivity()
    }

    private func firstUnfinished(in s: WorkoutSession, day: PlannedDay) -> (Int, Int) {
        for (i, ex) in day.exercises.enumerated() {
            let rows = s.sets[ex.exerciseID] ?? []
            if let j = rows.firstIndex(where: { !$0.done }) { return (i, j) }
        }
        return (max(0, day.exercises.count - 1), 0)
    }

    public func finish() {
        guard var s = session else { return }
        s.finishedAt = Date()
        sessions[s.id] = s
        session = nil
        restEndsAt = nil
        save()
        endActivity()
    }

    // MARK: Logging

    /// Marks the current set done, falling back to the prescription for anything untyped,
    /// then advances and starts the rest timer (or jumps straight into the superset).
    public func logCurrentSet(weight: Double? = nil, reps: Int? = nil, rir: Int? = nil) {
        guard var s = session, let day, let ex = currentExercise else { return }
        var rows = s.sets[ex.exerciseID] ?? ex.sets.map { _ in LoggedSet() }
        guard setIndex < rows.count else { return }

        let target = ex.sets[setIndex]
        var row = rows[setIndex]
        row.weight = weight ?? row.weight ?? lastWeight(for: ex.exerciseID, set: setIndex)
        row.reps   = reps   ?? row.reps   ?? target.reps.topRep
        row.rir    = rir    ?? row.rir    ?? target.rir
        row.done   = true
        rows[setIndex] = row
        s.sets[ex.exerciseID] = rows
        sessions[s.id] = s
        session = s

        if let w = row.weight {
            var arr = lastWeights[ex.exerciseID] ?? []
            while arr.count <= setIndex { arr.append(w) }
            arr[setIndex] = w
            lastWeights[ex.exerciseID] = arr
        }

        advanceAfterLog(day: day, ex: ex)
        save()
        updateActivity()
    }

    /// Un-tick the set we just logged.
    public func undoLastSet() {
        guard var s = session, let day else { return }
        var i = exerciseIndex, j = setIndex - 1
        if j < 0 {
            i = max(0, exerciseIndex - 1)
            j = (s.sets[day.exercises[i].exerciseID]?.count ?? 1) - 1
        }
        let exID = day.exercises[i].exerciseID
        guard var rows = s.sets[exID], j >= 0, j < rows.count else { return }
        rows[j].done = false
        s.sets[exID] = rows
        sessions[s.id] = s
        session = s
        exerciseIndex = i; setIndex = j
        restEndsAt = nil
        save()
        updateActivity()
    }

    private func advanceAfterLog(day: PlannedDay, ex: PlannedExercise) {
        let isLastSet = setIndex >= ex.sets.count - 1

        if ex.supersetInto != nil {
            // no rest — straight into the paired lift
            if isLastSet { moveToExercise(exerciseIndex + 1, in: day) }
            else { setIndex += 1 }
            restEndsAt = nil
            return
        }

        if isLastSet {
            moveToExercise(exerciseIndex + 1, in: day)
        } else {
            setIndex += 1
        }
        restEndsAt = ex.rest > 0 ? Date().addingTimeInterval(TimeInterval(ex.rest)) : nil
    }

    private func moveToExercise(_ i: Int, in day: PlannedDay) {
        guard i < day.exercises.count else {
            exerciseIndex = day.exercises.count - 1
            setIndex = max(0, (day.exercises.last?.sets.count ?? 1) - 1)
            return
        }
        exerciseIndex = i
        let rows = session?.sets[day.exercises[i].exerciseID] ?? []
        setIndex = rows.firstIndex(where: { !$0.done }) ?? 0
    }

    // MARK: Navigation

    public func nextExercise() {
        guard let day, exerciseIndex + 1 < day.exercises.count else { return }
        moveToExercise(exerciseIndex + 1, in: day)
        restEndsAt = nil
        save(); updateActivity()
    }

    public func previousExercise() {
        guard let day, exerciseIndex > 0 else { return }
        moveToExercise(exerciseIndex - 1, in: day)
        restEndsAt = nil
        save(); updateActivity()
    }

    public func jump(to index: Int, set: Int = 0) {
        guard let day, index >= 0, index < day.exercises.count else { return }
        exerciseIndex = index
        setIndex = min(set, day.exercises[index].sets.count - 1)
        restEndsAt = nil
        save(); updateActivity()
    }

    public func skipRest() {
        restEndsAt = nil
        save(); updateActivity()
    }

    public func addRest(_ seconds: Int) {
        restEndsAt = (restEndsAt ?? Date()).addingTimeInterval(TimeInterval(seconds))
        save(); updateActivity()
    }

    public func setValue(weight: Double?, reps: Int?, rir: Int?, exerciseID: String, set: Int) {
        guard var s = session, var rows = s.sets[exerciseID], set < rows.count else { return }
        if let weight { rows[set].weight = weight }
        if let reps { rows[set].reps = reps }
        if let rir { rows[set].rir = rir }
        s.sets[exerciseID] = rows
        sessions[s.id] = s
        session = s
        save()
    }

    // MARK: Block rotation

    public func rotateSplit() {
        block = Block(cycle: block.cycle + 1, startedAt: DateKey.string())
        save()
    }

    // MARK: Live Activity

    private func contentState() -> WorkoutAttributes.ContentState? {
        guard let day, let s = session, let ex = currentExercise else { return nil }
        let target = ex.sets[min(setIndex, ex.sets.count - 1)]
        return .init(
            exerciseName: ex.exercise.name,
            imageName: ex.exercise.image,
            exerciseIndex: exerciseIndex,
            totalExercises: day.exercises.count,
            setIndex: setIndex,
            totalSets: ex.sets.count,
            targetReps: target.reps,
            targetRIR: target.rir,
            perSide: ex.perSide,
            lastWeight: lastWeight(for: ex.exerciseID, set: setIndex),
            restEndsAt: restEndsAt,
            restDuration: ex.rest,
            supersetNext: ex.supersetInto.flatMap { SplitData.library[$0]?.name },
            doneSets: s.loggedCount,
            totalWorkoutSets: day.totalSets,
            isFinished: s.loggedCount >= day.totalSets
        )
    }

    public func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let day, let s = session, let state = contentState() else { return }
        endActivity()
        let attrs = WorkoutAttributes(dayName: day.name, dayID: day.id,
                                      kind: day.kind, sessionID: s.id)
        do {
            activity = try Activity.request(
                attributes: attrs,
                content: .init(state: state, staleDate: nil),
                pushType: nil)
        } catch {
            print("Live Activity failed to start: \(error)")
        }
    }

    public func updateActivity() {
        guard let activity, let state = contentState() else { return }
        Task {
            await activity.update(.init(state: state, staleDate: nil))
        }
    }

    public func endActivity() {
        guard let activity else { return }
        let a = activity
        self.activity = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }

    public var isActivityRunning: Bool { activity != nil }
}
