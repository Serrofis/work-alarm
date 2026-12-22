import Foundation

struct Reminder: Equatable {
    var id: String
    var date: Date
    var title: String
    var body: String
}

struct ReminderSettings: Codable, Equatable {
    /// Minutes before an event, or nil for no reminder.
    var eventMinutes: Int? = 30
    /// Events with their own choice, by event ID. -1 means no reminder.
    var own: [String: Int] = [:]
    /// Whether tasks remind at 09:00 on the day they are due.
    var tasks = true

    func minutes(for event: CalendarEvent) -> Int? {
        guard let choice = own[event.id] else { return eventMinutes }
        return choice < 0 ? nil : choice
    }
}

enum ReminderPlanner {
    /// iOS keeps at most 64 waiting notifications per app, so only the soonest are planned.
    static let limit = 60

    /// Shifts are left out, because they have alarms.
    static func plan(events: [CalendarEvent], tasks: [TaskItem], settings: ReminderSettings, now: Date, _ calendar: Calendar) -> [Reminder] {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_GB")
        time.timeZone = calendar.timeZone
        time.dateFormat = "HH:mm"

        var result = events.filter { !$0.isAllDay && !$0.isRota }.compactMap { event -> Reminder? in
            guard let minutes = settings.minutes(for: event) else { return nil }
            let place = event.location.isEmpty ? "" : ", " + event.location
            return Reminder(id: "event:" + event.id, date: event.start.addingTimeInterval(TimeInterval(-minutes * 60)),
                            title: event.title.isEmpty ? "Event" : event.title, body: "At " + time.string(from: event.start) + place)
        }
        if settings.tasks {
            result += tasks.filter { !$0.done }.compactMap { task in
                guard let day = Day.date(task.due, calendar),
                      let nine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) else { return nil }
                return Reminder(id: "task:" + task.id, date: nine, title: task.title, body: "Due today")
            }
        }
        return Array(result.filter { $0.date > now }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(limit))
    }
}
