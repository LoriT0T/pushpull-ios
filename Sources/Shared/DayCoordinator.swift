import Foundation
import ActivityKit
import UserNotifications

/// A notification that IS the goal, not a reminder of one: a dhikr, a line
/// from his own track, a claim, a word, a training truth, a place.
public struct Moment {
    public let id: String; public let title: String; public let body: String
    public let at: Date; public let url: String?
    public init(id: String, title: String, body: String, at: Date, url: String?) {
        self.id = id; self.title = title; self.body = body; self.at = at; self.url = url
    }
}

public struct QRow {
    public let key: String; public let label: String; public let ico: String
    public let app: String; public let at: Date?; public let done: Bool
    public let tickable: Bool; public let hash: String?
    public let brief: String
}

/// One activity per day, one batch of notifications per queue build, one
/// pending deep link for a tapped notification. Lives in Shared because the
/// lock-screen intent (whose type must compile in both targets) talks to it;
/// it only ever RUNS in the app process.
@MainActor
public final class DayCoordinator {
    public static let shared = DayCoordinator()
    private var askedNotifs = false
    /// The full snapshot, kept so an optimistic tick can find the task after
    /// next. Empty when an intent cold-launches the app in the background —
    /// then the tick falls back to promoting `after` from the activity state.
    private var rows: [QRow] = []
    private var moments: [Moment] = []

    public static let appNames = [
        "compound": "Compound", "jamal": "Jamāl", "anbiq": "Anbīq",
        "sakina": "Sakina", "gc": "Charisma Gym", "afaq": "Āfāq", "diwan": "Dīwān"]
    static func appName(_ id: String) -> String { appNames[id] ?? id }

    // ── the snapshot arriving from the page ──
    public func take(date: String, rows: [QRow], doneN: Int, total: Int,
                     moments: [Moment] = []) {
        self.rows = rows
        self.moments = moments
        let state = buildState(doneN: doneN, total: total)
        updateActivity(date: date, state: state)
        scheduleNotifications()
    }

    private func task(from r: QRow) -> DayAttributes.Task {
        DayAttributes.Task(key: r.key, label: r.label, ico: r.ico,
                           app: Self.appName(r.app), at: r.at, tickable: r.tickable,
                           hash: r.hash)
    }

    private func buildState(doneN: Int, total: Int) -> DayAttributes.ContentState {
        let now = Date()
        let open = rows.filter { !$0.done }
        let timed = open.filter { $0.at != nil }.sorted { $0.at! < $1.at! }
        let ahead = timed.filter { $0.at! > now }
        let next = ahead.first ?? timed.last ?? open.first
        let after = next.flatMap { n in
            ahead.first { $0.key != n.key } ?? open.first { $0.key != n.key }
        }
        return DayAttributes.ContentState(
            next: next.map(task(from:)), after: after.map(task(from:)),
            doneN: doneN, total: total)
    }

    // ── a tick from the lock screen ──
    /// Advance the card immediately; the page fulfils the write later. When
    /// the app was cold-launched for the intent and no snapshot exists, the
    /// activity's own `after` is promoted — less informed, never wrong.
    public func optimisticTick(key: String) async {
        if let i = rows.firstIndex(where: { $0.key == key }) {
            let r = rows[i]
            rows[i] = QRow(key: r.key, label: r.label, ico: r.ico, app: r.app,
                           at: r.at, done: true, tickable: r.tickable, hash: r.hash,
                           brief: r.brief)
        }
        for a in Activity<DayAttributes>.activities {
            let s = a.content.state
            guard s.next?.key == key else { continue }
            let newState: DayAttributes.ContentState = rows.isEmpty
                ? DayAttributes.ContentState(next: s.after, after: nil,
                                             doneN: s.doneN + 1, total: s.total)
                : buildState(doneN: s.doneN + 1, total: s.total)
            await a.update(ActivityContent(state: newState, staleDate: nil))
        }
    }

    private func updateActivity(date: String, state: DayAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        /* While a workout is live, the workout owns the lock screen. Two cards
           from one app stack, and iOS fronts whichever updated last — which
           buried the rest timer under the day's schedule mid-set. The day
           yields for the hour and comes back with the next queue publish. */
        if !Activity<WorkoutAttributes>.activities.isEmpty {
            Task { for a in Activity<DayAttributes>.activities {
                await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        Task {
            for a in Activity<DayAttributes>.activities where a.attributes.date != date {
                await a.end(nil, dismissalPolicy: .immediate)
            }
            if let a = Activity<DayAttributes>.activities.first(where: { $0.attributes.date == date }) {
                await a.update(ActivityContent(state: state, staleDate: nil))
            } else {
                _ = try? Activity.request(attributes: DayAttributes(date: date),
                                          content: ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    // ── notifications: the page's own times, delivered by the OS ──
    /// Category DIWAN_TASK carries a Done button for tickable tasks — the same
    /// TickQueue path as the activity, so a task can be finished from the
    /// banner without unlocking. Rebuilt wholesale on every snapshot so a
    /// ticked task's reminder disappears instead of firing as a ghost.
    private func scheduleNotifications() {
        let center = UNUserNotificationCenter.current()
        if !askedNotifs {
            askedNotifs = true
            let done = UNNotificationAction(identifier: "DONE", title: "Done ✓",
                                            options: [])
            let cat = UNNotificationCategory(identifier: "DIWAN_TASK", actions: [done],
                                             intentIdentifiers: [], options: [])
            center.setNotificationCategories([cat])
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
        let now = Date()
        let due = rows.filter { !$0.done && $0.at != nil && $0.at! > now }.prefix(30)
        let dueMoments = moments.filter { $0.at > now }.prefix(8)
        center.getPendingNotificationRequests { pending in
            let ours = pending.map(\.identifier).filter { $0.hasPrefix("diwan.") }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            /* The moments: content, not chores. No action button — the payload
               IS the payoff; tapping just opens the thing it came from. */
            for m in dueMoments {
                let c = UNMutableNotificationContent()
                c.title = m.title
                c.body = m.body
                c.sound = nil
                c.userInfo = ["key": "", "hash": m.url ?? ""]
                let comps = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute], from: m.at)
                center.add(UNNotificationRequest(
                    identifier: "diwan.\(m.id)", content: c,
                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
            for r in due {
                let c = UNMutableNotificationContent()
                c.title = "\(r.ico) \(r.label)"
                /* The push, not the publisher: a reminder whose body was just
                   "Compound" read as the wrong app talking and said nothing.
                   The task's own brief carries the reason; the app name only
                   appears when there is nothing better to say. */
                c.body = r.brief.isEmpty ? (Self.appNames[r.app] ?? r.app) : r.brief
                c.sound = .default
                c.categoryIdentifier = r.tickable ? "DIWAN_TASK" : ""
                c.userInfo = ["key": r.key, "hash": r.hash ?? ""]
                let comps = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute], from: r.at!)
                center.add(UNNotificationRequest(
                    identifier: "diwan.\(r.key)",
                    content: c,
                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }
    }
}
