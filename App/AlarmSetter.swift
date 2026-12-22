import ActivityKit
import AlarmKit
import SwiftUI

struct WorkAlarmMetadata: AlarmMetadata {}

/// Keeps the system alarms matched to the planned ones.
enum AlarmSetter {
    /// Returns the alarms that are really set, and a message when some couldn't be.
    static func apply(_ wanted: [PlannedAlarm], tint: Color) async throws -> (set: [PlannedAlarm], problem: String?) {
        let manager = AlarmManager.shared
        guard try await manager.requestAuthorization() == .authorized else { throw HubError.alarmAccess }

        let current = try manager.alarms
        // An alarm that is ringing right now is no longer "wanted", but must not be silenced.
        let ringing = Set(current.filter { $0.state == .alerting }.map(\.id))
        let changes = AlarmPlanner.changes(existing: Set(current.map(\.id)), wanted: wanted)
        for id in changes.cancel.subtracting(ringing) { try? manager.cancel(id: id) }

        var problem: String?
        for alarm in changes.add {
            do {
                _ = try await manager.schedule(id: alarm.id, configuration: configuration(for: alarm, tint))
            } catch {
                problem = error.localizedDescription   // Soonest alarms go first, so those are the ones that get set.
                break
            }
        }
        let ids = Set(try manager.alarms.map(\.id))
        let set = wanted.filter { ids.contains($0.id) }
        return (set, problem.map { "Only \(set.count) of \(wanted.count) alarms could be set. \($0)" })
    }

    private static func configuration(for alarm: PlannedAlarm, _ tint: Color) -> AlarmManager.AlarmConfiguration<WorkAlarmMetadata> {
        let title: LocalizedStringResource = "Work in \(alarm.minutesBefore) minutes"
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title, secondaryButton: nil, secondaryButtonBehavior: nil)
        } else {
            alert = AlarmPresentation.Alert(
                title: title,
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
                secondaryButton: nil, secondaryButtonBehavior: nil)
        }
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                                         metadata: WorkAlarmMetadata(), tintColor: tint)
        return AlarmManager.AlarmConfiguration(
            countdownDuration: nil, schedule: .fixed(alarm.fireDate), attributes: attributes,
            stopIntent: nil, secondaryIntent: nil, sound: .default)
    }
}
