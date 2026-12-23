import UserNotifications

/// Sets the waiting reminders, and tells about changed shifts.
enum Notifier {
    @MainActor private static var last: [Reminder]?

    @MainActor static func apply(_ reminders: [Reminder]) async {
        guard reminders != last else { return }
        last = reminders
        let center = UNUserNotificationCenter.current()
        if !reminders.isEmpty { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        // Every waiting notification is a reminder: shift changes are shown at once.
        center.removeAllPendingNotificationRequests()
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            // Without waiting for each, as there can be sixty.
            center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger), withCompletionHandler: nil)
        }
    }

    static func shiftsChanged(_ changes: [String]) async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        let content = UNMutableNotificationContent()
        content.title = changes.count == 1 ? "A shift changed" : "\(changes.count) shifts changed"
        content.body = changes.joined(separator: "\n")
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: "shifts-\(UUID())", content: content, trigger: nil))
    }
}
