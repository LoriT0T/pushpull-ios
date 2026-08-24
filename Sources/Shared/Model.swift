import Foundation

// MARK: - Static plan types

public struct Exercise: Identifiable, Hashable, Codable {
    public let id: String
    public let name: String
    public let image: String?
    public let tags: [String]
    public let cue: String
}

public struct SetTarget: Hashable, Codable {
    public let reps: String      // "6" or "5-6"
    public let rir: Int
}

public struct Slot: Hashable, Codable {
    public let pool: String
    public let offset: Int
    public let rest: Int         // seconds; 0 means superset straight into the next lift
    public let superset: Bool
    public let perSide: Bool
    public let sets: [SetTarget]
}

public struct DayTemplate: Identifiable, Hashable, Codable {
    public let id: String
    public let name: String
    public let kind: String      // "push" | "pull"
    public let minutes: Int
    public let weekday: Int      // 1 = Monday … 5 = Friday
    public let focus: String
    public let slots: [Slot]
}

// MARK: - A concrete plan for one block

public struct PlannedExercise: Identifiable, Hashable {
    public var id: String { exerciseID }
    public let exerciseID: String
    public let rest: Int
    public let sets: [SetTarget]
    public let perSide: Bool
    public let supersetInto: String?   // exercise id to run straight into, if any

    public var exercise: Exercise { SplitData.library[exerciseID]! }
}

public struct PlannedDay: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let kind: String
    public let minutes: Int
    public let weekday: Int
    public let focus: String
    public let exercises: [PlannedExercise]

    public var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    public var isPush: Bool { kind == "push" }
}

public enum Split {
    /// Build the concrete 4-day plan for a block. Cycle 0 is the original split,
    /// reproduced exactly — the day-2 angle offsets only kick in from cycle 1.
    public static func build(cycle: Int) -> [PlannedDay] {
        SplitData.template.map { day in
            let picks: [String] = day.slots.map { slot in
                let pool = SplitData.pools[slot.pool]!
                let shift = cycle == 0 ? 0 : slot.offset
                return pool[(cycle + shift) % pool.count]
            }
            let exercises: [PlannedExercise] = day.slots.enumerated().map { i, slot in
                let next: String? = (slot.superset && i + 1 < picks.count) ? picks[i + 1] : nil
                return PlannedExercise(exerciseID: picks[i], rest: slot.rest,
                                       sets: slot.sets, perSide: slot.perSide,
                                       supersetInto: next)
            }
            return PlannedDay(id: day.id, name: day.name, kind: day.kind,
                              minutes: day.minutes, weekday: day.weekday,
                              focus: day.focus, exercises: exercises)
        }
    }

    /// The session scheduled for a given weekday, or nil on a rest day.
    public static func day(forWeekday weekday: Int, in plan: [PlannedDay]) -> PlannedDay? {
        plan.first { $0.weekday == weekday }
    }
}

// MARK: - Logged work

public struct LoggedSet: Codable, Hashable, Identifiable {
    public var id = UUID()
    public var weight: Double?
    public var reps: Int?
    public var rir: Int?
    public var done: Bool = false
    /// Deliberately not done — the muscle was gone, the set was let go. Kept
    /// distinct from "never touched" so the session reads honestly afterwards.
    /// Optional so sessions logged before this field existed still decode.
    public var skipped: Bool?
    /// When it was ticked — undo uses this to find the genuinely last set,
    /// which is not the highest index once supersets interleave.
    public var completedAt: Date?

    public init(weight: Double? = nil, reps: Int? = nil, rir: Int? = nil,
                done: Bool = false, completedAt: Date? = nil) {
        self.weight = weight; self.reps = reps; self.rir = rir
        self.done = done; self.completedAt = completedAt
    }
}

public struct WorkoutSession: Codable, Identifiable, Hashable {
    public var id: String            // "2026-08-20|pushA"
    public var dayID: String
    public var date: String          // yyyy-MM-dd
    public var cycle: Int
    public var startedAt: Date?
    public var finishedAt: Date?
    public var sets: [String: [LoggedSet]] = [:]   // exerciseID -> sets

    public var loggedCount: Int { sets.values.flatMap { $0 }.filter(\.done).count }

    public var volume: Double {
        sets.values.flatMap { $0 }
            .filter { $0.done }
            .reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps ?? 0) }
    }
}

// MARK: - Small helpers

public extension String {
    /// "5-6" -> 6 ; "12" -> 12
    var topRep: Int { Int(split(separator: "-").last.map(String.init) ?? "") ?? 0 }
}

public enum DateKey {
    public static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
    public static func string(_ d: Date = Date()) -> String { fmt.string(from: d) }

    /// 1 = Monday … 7 = Sunday, matching the plan's `weekday`.
    public static func weekdayMonFirst(_ d: Date = Date()) -> Int {
        let c = Calendar.current.component(.weekday, from: d)  // 1 = Sunday
        return c == 1 ? 7 : c - 1
    }
}
