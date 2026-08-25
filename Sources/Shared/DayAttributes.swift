import Foundation
import ActivityKit

/// The day itself, on the Lock Screen — Dīwān's queue reduced to the one line
/// that matters right now. The web page computes the queue (it is the only
/// thing that knows all six apps); this is the contract for showing it, plus
/// just enough of the FOLLOWING task that a lock-screen tick can advance the
/// card without waking the page.
public struct DayAttributes: ActivityAttributes {

    public struct Task: Codable, Hashable {
        public var key: String
        public var label: String
        public var ico: String
        public var app: String
        public var at: Date?
        /// Whether the lock screen may offer a Done button. Tasks a checkbox
        /// would fake — a journal, a number, a field entry — carry false.
        public var tickable: Bool
        /// The row's own destination, so a tap on the card lands inside the
        /// task's app — not on a front page.
        public var hash: String?

        public init(key: String, label: String, ico: String, app: String,
                    at: Date?, tickable: Bool, hash: String? = nil) {
            self.key = key; self.label = label; self.ico = ico
            self.app = app; self.at = at; self.tickable = tickable; self.hash = hash
        }
    }

    public struct ContentState: Codable, Hashable {
        public var next: Task?
        public var after: Task?
        public var doneN: Int
        public var total: Int

        public init(next: Task?, after: Task?, doneN: Int, total: Int) {
            self.next = next; self.after = after
            self.doneN = doneN; self.total = total
        }

        public var allDone: Bool { next == nil }
        public var progress: Double { total == 0 ? 0 : Double(doneN) / Double(total) }
    }

    public var date: String                 // "2026-08-24" — one activity per day
    public init(date: String) { self.date = date }
}
