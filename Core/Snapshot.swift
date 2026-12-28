import Foundation

/// The last good copy of everything, kept on the iPhone. The app opens with it and the widgets read it.
struct Snapshot: Codable, Equatable {
    var saved: Date
    var sheetRead: Date?
    var shifts: [Shift] = []
    var calendars: [HubCalendar] = []
    var events: [CalendarEvent] = []
    var tasks: [TaskItem] = []
    /// Days when both people are off, as "YYYY-MM-DD".
    var bothOff: [String] = []
    var alarms: [PlannedAlarm] = []
    /// Calendars that dropped off the hub's list, and since when.
    var missing: [String: Date]? = nil
    /// Weather, news and more from the other web apps.
    var front: FrontPage? = nil
    /// Calendars switched off in the settings, for the widgets.
    var hidden: Set<String>? = nil
    /// Names of events to leave out. Nil is the usual ones.
    var hiddenNames: [String]? = nil
    var theme: Theme? = nil
    /// Whether the Lock Screen leaves out what events and tasks are called.
    var hidesNames: Bool? = nil

    /// The first shift that hasn't started yet.
    func nextShift(after now: Date) -> Shift? { shifts.first { $0.start > now } }
    func nextAlarm(after now: Date) -> PlannedAlarm? { alarms.first { $0.fireDate > now } }
    var openTasks: [TaskItem] { TaskItem.ordered(tasks.filter { !$0.done }) }

    /// Open tasks for the card on the Lock Screen: today's and late ones, or all.
    func cardTasks(dueOnly: Bool, now: Date, _ calendar: Calendar) -> [TaskItem] {
        let today = Day.key(now, calendar)
        return openTasks.filter { !dueOnly || !$0.due.isEmpty && $0.due <= today }
    }

    func withoutHidden() -> Snapshot {
        var copy = self
        copy.events = events.shown(hiding: hidden ?? [], names: hiddenNames)
        return copy
    }

    /// Whether a widget would look the same with either. When something was read doesn't matter for that.
    func looksLike(_ other: Snapshot) -> Bool {
        func plain(_ snapshot: Snapshot) -> Snapshot {
            var copy = snapshot
            copy.saved = .distantPast
            copy.sheetRead = nil
            copy.front?.read = nil
            return copy
        }
        return plain(self) == plain(other)
    }

    /// Takes over a new list of calendars. A Google calendar drops off the list when Google doesn't
    /// answer, so one that is missing stays for a day before it counts as removed.
    mutating func take(calendars new: [HubCalendar], now: Date) {
        let listed = Set(new.map(\.id))
        var since: [String: Date] = [:]
        let kept = calendars.filter { old in
            guard !listed.contains(old.id) else { return false }
            let start = missing?[old.id] ?? now
            since[old.id] = start
            return now.timeIntervalSince(start) < 86_400
        }
        missing = since.filter { id, _ in kept.contains { $0.id == id } }
        calendars = new + kept
    }
}
