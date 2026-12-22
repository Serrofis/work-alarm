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

    /// The first shift that hasn't started yet.
    func nextShift(after now: Date) -> Shift? { shifts.first { $0.start > now } }
    func nextAlarm(after now: Date) -> PlannedAlarm? { alarms.first { $0.fireDate > now } }
    var openTasks: [TaskItem] { TaskItem.ordered(tasks.filter { !$0.done }) }
}
