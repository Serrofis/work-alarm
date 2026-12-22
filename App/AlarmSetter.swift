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

        let current = try manager.alarms.filter { !isTimer($0.id) }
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

    static func alert(_ title: LocalizedStringResource) -> AlarmPresentation.Alert {
        if #available(iOS 26.1, *) {
            AlarmPresentation.Alert(title: title, secondaryButton: nil, secondaryButtonBehavior: nil)
        } else {
            AlarmPresentation.Alert(
                title: title,
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
                secondaryButton: nil, secondaryButtonBehavior: nil)
        }
    }

    /// Timers start with the same four bytes, so that setting the work alarms leaves them alone.
    static func timerID() -> UUID {
        var bytes = UUID().uuid
        (bytes.0, bytes.1, bytes.2, bytes.3) = (0x54, 0x49, 0x4D, 0x52)
        return UUID(uuid: bytes)
    }
    static func isTimer(_ id: UUID) -> Bool { (id.uuid.0, id.uuid.1, id.uuid.2, id.uuid.3) == (0x54, 0x49, 0x4D, 0x52) }

    private static func configuration(for alarm: PlannedAlarm, _ tint: Color) -> AlarmManager.AlarmConfiguration<WorkAlarmMetadata> {
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert("Work in \(alarm.minutesBefore) minutes")),
                                         metadata: WorkAlarmMetadata(), tintColor: tint)
        return AlarmManager.AlarmConfiguration(
            countdownDuration: nil, schedule: .fixed(alarm.fireDate), attributes: attributes,
            stopIntent: AlarmStopped(), secondaryIntent: nil, sound: .default)
    }
}
