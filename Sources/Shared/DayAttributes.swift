import Foundation
import ActivityKit

/// The day itself, on the Lock Screen — Dīwān's queue reduced to the one line
/// that matters right now. The web page computes the queue (it is the only
/// thing that knows all six apps); this is just the contract for showing it.
public struct DayAttributes: ActivityAttributes {

    public struct ContentState: Codable, Hashable {
        public var nextLabel: String        // "Maghrib" / "Zone 2 base"
        public var nextIco: String          // the row's emoji, or "◈"
        public var nextApp: String          // "Sakina"
        public var nextAt: Date?            // nil = untimed
        public var afterLabel: String?      // the one after, for a second line
        public var doneN: Int
        public var total: Int
        public var allDone: Bool

        public init(nextLabel: String, nextIco: String, nextApp: String,
                    nextAt: Date?, afterLabel: String?, doneN: Int, total: Int,
                    allDone: Bool) {
            self.nextLabel = nextLabel; self.nextIco = nextIco
            self.nextApp = nextApp; self.nextAt = nextAt
            self.afterLabel = afterLabel; self.doneN = doneN
            self.total = total; self.allDone = allDone
        }

        public var progress: Double { total == 0 ? 0 : Double(doneN) / Double(total) }
    }

    public var date: String                 // "2026-08-24" — one activity per day
    public init(date: String) { self.date = date }
}
