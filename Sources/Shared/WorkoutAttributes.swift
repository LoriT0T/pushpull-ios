import Foundation
import ActivityKit

/// The contract between the app and the Lock Screen / Dynamic Island.
/// Everything the widget renders lives in `ContentState` — the widget never
/// reads app storage directly, which keeps it working without an App Group.
public struct WorkoutAttributes: ActivityAttributes {

    public struct ContentState: Codable, Hashable {
        // where we are
        public var exerciseName: String
        public var imageName: String?
        public var exerciseIndex: Int          // 0-based
        public var totalExercises: Int
        public var setIndex: Int               // 0-based, within this exercise
        public var totalSets: Int

        // what to do
        public var targetReps: String          // "6" or "5-6"
        public var targetRIR: Int
        public var perSide: Bool
        public var lastWeight: Double?         // what he used last time, if known

        // rest / superset
        public var restEndsAt: Date?           // non-nil while resting
        public var restDuration: Int
        public var supersetNext: String?       // straight into this lift, no rest

        // progress
        public var doneSets: Int
        public var totalWorkoutSets: Int
        public var isFinished: Bool

        public init(exerciseName: String, imageName: String?, exerciseIndex: Int,
                    totalExercises: Int, setIndex: Int, totalSets: Int,
                    targetReps: String, targetRIR: Int, perSide: Bool,
                    lastWeight: Double?, restEndsAt: Date?, restDuration: Int,
                    supersetNext: String?, doneSets: Int, totalWorkoutSets: Int,
                    isFinished: Bool) {
            self.exerciseName = exerciseName; self.imageName = imageName
            self.exerciseIndex = exerciseIndex; self.totalExercises = totalExercises
            self.setIndex = setIndex; self.totalSets = totalSets
            self.targetReps = targetReps; self.targetRIR = targetRIR
            self.perSide = perSide; self.lastWeight = lastWeight
            self.restEndsAt = restEndsAt; self.restDuration = restDuration
            self.supersetNext = supersetNext; self.doneSets = doneSets
            self.totalWorkoutSets = totalWorkoutSets; self.isFinished = isFinished
        }

        public var isResting: Bool {
            guard let restEndsAt else { return false }
            return restEndsAt > Date()
        }

        /// "Set 2 of 3"
        public var setLabel: String { "Set \(setIndex + 1) of \(totalSets)" }

        /// "6 reps @ 2 RIR" — the whole prescription on one line.
        public var prescription: String {
            let unit = perSide ? "per side" : "reps"
            return "\(targetReps) \(unit) @ \(targetRIR) RIR"
        }

        public var progress: Double {
            totalWorkoutSets == 0 ? 0 : Double(doneSets) / Double(totalWorkoutSets)
        }
    }

    // fixed for the life of the activity
    public var dayName: String       // "Push A"
    public var dayID: String
    public var kind: String          // "push" | "pull"
    public var sessionID: String

    public init(dayName: String, dayID: String, kind: String, sessionID: String) {
        self.dayName = dayName; self.dayID = dayID
        self.kind = kind; self.sessionID = sessionID
    }
}
