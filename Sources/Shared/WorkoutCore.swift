import Foundation

/// All workout state and advance logic, with **no** ActivityKit, SwiftUI or Combine
/// dependency — so it compiles and is testable on any platform.
/// `WorkoutEngine` is a thin observable wrapper that adds persistence and the
/// Live Activity mirror on top of this.
public struct WorkoutCore: Codable, Equatable {

    public struct Block: Codable, Equatable {
        public var cycle: Int
        public var startedAt: String
        public init(cycle: Int = 0, startedAt: String = DateKey.string()) {
            self.cycle = cycle; self.startedAt = startedAt
        }
        public func daysLive(now: Date = Date()) -> Int {
            guard let s = DateKey.fmt.date(from: startedAt) else { return 0 }
            let days = Calendar.current.dateComponents([.day], from: s, to: now).day ?? 0
            return max(0, days)
        }
        public func isRotationDue(now: Date = Date()) -> Bool {
            daysLive(now: now) >= SplitData.blockWeeks * 7
        }
    }

    public var block = Block()
    public var sessions: [String: WorkoutSession] = [:]
    public var archivedBlocks: [Block] = []
    public var lastWeights: [String: [Double]] = [:]
    public var activeSessionID: String?
    public var exerciseIndex = 0
    public var setIndex = 0
    public var restEndsAt: Date?

    public init() {}

    // MARK: Derived

    public var plan: [PlannedDay] { Split.build(cycle: block.cycle) }

    public var session: WorkoutSession? {
        get { activeSessionID.flatMap { sessions[$0] } }
        set { if let id = activeSessionID, let newValue { sessions[id] = newValue } }
    }

    public var day: PlannedDay? {
        guard let s = session else { return nil }
        return plan.first { $0.id == s.dayID }
    }

    public var currentExercise: PlannedExercise? {
        guard let day, day.exercises.indices.contains(exerciseIndex) else { return nil }
        return day.exercises[exerciseIndex]
    }

    /// True when this exercise is the *receiving* half of a superset — the one that
    /// carries the rest interval and sends you back to its partner.
    public func isSupersetPartner(_ index: Int, in day: PlannedDay) -> Bool {
        guard index > 0 else { return false }
        return day.exercises[index - 1].supersetInto == day.exercises[index].exerciseID
    }

    public func lastWeight(for exerciseID: String, set: Int) -> Double? {
        guard let arr = lastWeights[exerciseID], !arr.isEmpty else { return nil }
        return set < arr.count ? arr[set] : arr.last
    }

    // MARK: Session lifecycle

    public static func sessionID(_ dayID: String, date: String = DateKey.string()) -> String {
        "\(date)|\(dayID)"
    }

    public mutating func start(day: PlannedDay, date: String = DateKey.string(), now: Date = Date()) {
        let id = Self.sessionID(day.id, date: date)
        var s = sessions[id] ?? WorkoutSession(id: id, dayID: day.id, date: date,
                                               cycle: block.cycle, startedAt: now, finishedAt: nil)
        for ex in day.exercises where s.sets[ex.exerciseID] == nil {
            s.sets[ex.exerciseID] = ex.sets.map { _ in LoggedSet() }
        }
        if s.startedAt == nil { s.startedAt = now }
        s.finishedAt = nil
        sessions[id] = s
        activeSessionID = id
        let resume = firstUnfinished(in: s, day: day)
        exerciseIndex = resume.exercise
        setIndex = resume.set
        restEndsAt = nil
    }

    public mutating func finish(now: Date = Date()) {
        guard let id = activeSessionID, var s = sessions[id] else { return }
        s.finishedAt = now
        sessions[id] = s
        activeSessionID = nil
        restEndsAt = nil
    }

    func firstUnfinished(in s: WorkoutSession, day: PlannedDay) -> (exercise: Int, set: Int) {
        for (i, ex) in day.exercises.enumerated() {
            let rows = s.sets[ex.exerciseID] ?? []
            if let j = rows.firstIndex(where: { !$0.done }) { return (i, j) }
        }
        return (max(0, day.exercises.count - 1), 0)
    }

    // MARK: Logging

    @discardableResult
    public mutating func logCurrentSet(weight: Double? = nil, reps: Int? = nil,
                                       rir: Int? = nil, now: Date = Date()) -> Bool {
        guard let day, let ex = currentExercise,
              let id = activeSessionID, var s = sessions[id],
              var rows = s.sets[ex.exerciseID], rows.indices.contains(setIndex)
        else { return false }

        let target = ex.sets[setIndex]
        var row = rows[setIndex]
        row.weight = weight ?? row.weight ?? lastWeight(for: ex.exerciseID, set: setIndex)
        row.reps   = reps   ?? row.reps   ?? target.reps.topRep
        row.rir    = rir    ?? row.rir    ?? target.rir
        row.done   = true
        row.completedAt = now
        rows[setIndex] = row
        s.sets[ex.exerciseID] = rows
        sessions[id] = s

        if let w = row.weight { recordWeight(w, for: ex.exerciseID, set: setIndex) }
        advance(day: day, from: exerciseIndex, set: setIndex, now: now)
        return true
    }

    /// Let the current set go — too fatigued, nothing to log — and move on
    /// WITHOUT the rest timer: rest is for a muscle that just worked.
    public mutating func skipCurrentSet(now: Date = Date()) -> Bool {
        guard let day, let ex = currentExercise,
              let id = activeSessionID, var s = sessions[id],
              var rows = s.sets[ex.exerciseID], rows.indices.contains(setIndex)
        else { return false }
        var row = rows[setIndex]
        row.done = false
        row.skipped = true
        row.completedAt = now
        rows[setIndex] = row
        s.sets[ex.exerciseID] = rows
        sessions[id] = s
        advance(day: day, from: exerciseIndex, set: setIndex, now: now)
        restEndsAt = nil
        return true
    }

    mutating func recordWeight(_ w: Double, for exerciseID: String, set: Int) {
        var arr = lastWeights[exerciseID] ?? []
        while arr.count <= set { arr.append(w) }
        arr[set] = w
        lastWeights[exerciseID] = arr
    }

    /// Where to go after logging set `set` of exercise `i`.
    ///
    /// Supersets alternate the way they do in the gym: A1 → B1 → rest → A2 → B2 → rest.
    /// The first lift carries 0s rest and hands straight over; the partner carries the
    /// real rest interval and sends you back for the next round.
    mutating func advance(day: PlannedDay, from i: Int, set: Int, now: Date) {
        let ex = day.exercises[i]

        // A-half of a superset: straight into the partner, same set number, no rest.
        if ex.supersetInto != nil, day.exercises.indices.contains(i + 1) {
            exerciseIndex = i + 1
            setIndex = min(set, day.exercises[i + 1].sets.count - 1)
            restEndsAt = nil
            return
        }

        // B-half: take the rest, then go back to the partner for the next round.
        if isSupersetPartner(i, in: day) {
            let partner = i - 1
            restEndsAt = ex.rest > 0 ? now.addingTimeInterval(TimeInterval(ex.rest)) : nil
            if set + 1 < day.exercises[partner].sets.count {
                exerciseIndex = partner
                setIndex = set + 1
            } else {
                moveToExercise(i + 1, in: day)
            }
            return
        }

        // Ordinary lift.
        if set + 1 < ex.sets.count {
            setIndex = set + 1
        } else {
            moveToExercise(i + 1, in: day)
        }
        restEndsAt = ex.rest > 0 ? now.addingTimeInterval(TimeInterval(ex.rest)) : nil
    }

    mutating func moveToExercise(_ i: Int, in day: PlannedDay) {
        guard day.exercises.indices.contains(i) else {
            exerciseIndex = max(0, day.exercises.count - 1)
            setIndex = max(0, (day.exercises.last?.sets.count ?? 1) - 1)
            return
        }
        exerciseIndex = i
        let rows = session?.sets[day.exercises[i].exerciseID] ?? []
        setIndex = rows.firstIndex(where: { !$0.done }) ?? 0
    }

    /// Un-tick the most recently completed set and park the cursor on it.
    public mutating func undoLastSet() {
        guard let day, let id = activeSessionID, var s = sessions[id] else { return }
        var best: (exercise: Int, set: Int, at: Date)?
        for (i, ex) in day.exercises.enumerated() {
            for (j, row) in (s.sets[ex.exerciseID] ?? []).enumerated() where row.done {
                let stamp = row.completedAt ?? .distantPast
                if best == nil || stamp >= best!.at { best = (i, j, stamp) }
            }
        }
        guard let target = best else { return }
        let exID = day.exercises[target.exercise].exerciseID
        s.sets[exID]?[target.set].done = false
        sessions[id] = s
        exerciseIndex = target.exercise
        setIndex = target.set
        restEndsAt = nil
    }

    /// Clear one specific set — what tapping an already-ticked row should do.
    public mutating func untick(exerciseID: String, set: Int) {
        guard let id = activeSessionID, var s = sessions[id],
              var rows = s.sets[exerciseID], rows.indices.contains(set) else { return }
        rows[set].done = false
        rows[set].completedAt = nil
        s.sets[exerciseID] = rows
        sessions[id] = s
        if let day, let i = day.exercises.firstIndex(where: { $0.exerciseID == exerciseID }) {
            exerciseIndex = i
            setIndex = set
        }
        restEndsAt = nil
    }

    // MARK: Navigation

    public mutating func nextExercise() {
        guard let day, exerciseIndex + 1 < day.exercises.count else { return }
        moveToExercise(exerciseIndex + 1, in: day)
        restEndsAt = nil
    }

    public mutating func previousExercise() {
        guard let day, exerciseIndex > 0 else { return }
        moveToExercise(exerciseIndex - 1, in: day)
        restEndsAt = nil
    }

    public mutating func jump(to index: Int, set: Int = 0) {
        guard let day, day.exercises.indices.contains(index) else { return }
        exerciseIndex = index
        setIndex = min(max(0, set), day.exercises[index].sets.count - 1)
        restEndsAt = nil
    }

    public mutating func skipRest() { restEndsAt = nil }

    public mutating func addRest(_ seconds: Int, now: Date = Date()) {
        restEndsAt = (restEndsAt ?? now).addingTimeInterval(TimeInterval(seconds))
    }

    public mutating func setValue(weight: Double?, reps: Int?, rir: Int?,
                                  exerciseID: String, set: Int) {
        guard let id = activeSessionID, var s = sessions[id],
              var rows = s.sets[exerciseID], rows.indices.contains(set) else { return }
        if let weight { rows[set].weight = weight }
        if let reps { rows[set].reps = reps }
        if let rir { rows[set].rir = rir }
        s.sets[exerciseID] = rows
        sessions[id] = s
    }

    // MARK: Block rotation

    public mutating func rotateSplit(now: Date = Date()) {
        archivedBlocks.append(block)
        block = Block(cycle: block.cycle + 1, startedAt: DateKey.string(now))
    }
}
