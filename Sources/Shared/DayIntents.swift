import Foundation
import AppIntents

/// A tick recorded from the lock screen. The write is NOT performed here —
/// the page's own write path is the only thing allowed to log a task, so this
/// records the wish, updates the activity optimistically, and the page
/// fulfils and ACKs it the next time it runs. If the page never comes back,
/// the tick never happened — which is the correct failure, and the opposite
/// of a native half-copy quietly diverging from the store.
public struct TickDayTaskIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Mark done"
    public static var description = IntentDescription("Tick the current task on the day's queue.")

    @Parameter(title: "Task key") public var key: String

    public init() { }
    public init(key: String) { self.key = key }

    public func perform() async throws -> some IntentResult {
        TickQueue.add(key)
        await DayCoordinator.shared.optimisticTick(key: key)
        return .result()
    }
}

/// The pending ticks, in UserDefaults — safe to write from a background
/// intent at any moment, delivered to the page on its next breath, removed
/// only on the page's ACK.
public enum TickQueue {
    private static let key = "diwan.pendingTicks"
    public static func pending() -> [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }
    public static func add(_ k: String) {
        var p = pending()
        guard !p.contains(k) else { return }
        p.append(k)
        UserDefaults.standard.set(p, forKey: key)
    }
    public static func ack(_ keys: [String]) {
        let gone = Set(keys)
        UserDefaults.standard.set(pending().filter { !gone.contains($0) }, forKey: key)
    }
}
