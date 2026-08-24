import Foundation
import AppIntents

/// Buttons on the Lock Screen / Dynamic Island.
///
/// `LiveActivityIntent` runs in the *app's* process, not the widget's, so these can
/// touch the real workout state. iOS launches the app in the background to perform
/// them — the phone stays locked and nothing comes to the foreground.

public struct LogSetIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Log set"
    public static var description = IntentDescription("Mark the current set as done and start the rest timer.")
    public init() {}

    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.logCurrentSet()
        return .result()
    }
}

public struct NextExerciseIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Next exercise"
    public init() {}

    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.nextExercise()
        return .result()
    }
}

public struct PreviousExerciseIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Previous exercise"
    public init() {}

    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.previousExercise()
        return .result()
    }
}

public struct SkipRestIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Skip rest"
    public init() {}

    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.skipRest()
        return .result()
    }
}

public struct AddRestIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Add 30 seconds"
    public init() {}

    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.addRest(30)
        return .result()
    }
}

public struct UndoSetIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Undo last set"
    public init() {}

    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.undoLastSet()
        return .result()
    }
}

public struct FinishWorkoutIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Finish workout"
    public init() {}

    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.finish()
        return .result()
    }
}

/* ── numbers from the lock screen ──
   No keyboard exists there, so a stepper is the honest ceiling: ±2.5 kg,
   ±1 rep, displayed live on the activity, committed by Log through the same
   call the in-app buttons use. Full detail, nothing faked. */

public struct WeightUpIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Weight up"
    public init() {}
    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.adjustWeight(2.5); return .result()
    }
}
public struct WeightDownIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Weight down"
    public init() {}
    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.adjustWeight(-2.5); return .result()
    }
}
public struct RepsUpIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "One more rep"
    public init() {}
    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.adjustReps(1); return .result()
    }
}
public struct RepsDownIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "One less rep"
    public init() {}
    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.adjustReps(-1); return .result()
    }
}

/// The honest out. Fatigue is information, not failure — the set is marked
/// let-go (never faked as done), the cursor moves on, and no rest timer runs,
/// because rest is for a muscle that just worked.
public struct SkipSetIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Skip set"
    public static var description = IntentDescription("Let this set go and move on. It is recorded as skipped, never as done.")
    public init() {}
    public func perform() async throws -> some IntentResult {
        await WorkoutEngine.shared.skipCurrentSet()
        return .result()
    }
}
