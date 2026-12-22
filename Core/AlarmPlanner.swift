import Foundation

/// One stretch of work.
struct Shift: Identifiable, Equatable, Codable {
    var start: Date
    var end: Date
    var id: Date { start }
}

struct PlannedAlarm: Identifiable, Equatable {
    var fireDate: Date
    var minutesBefore: Int

    /// The same time and lead always give the same ID, so a re-sync can tell
    /// which alarms are already set without keeping its own list.
    var id: UUID {
        let seconds = UInt64(bitPattern: Int64(fireDate.timeIntervalSince1970.rounded()))
        let lead = UInt64(minutesBefore)
        let s = (0..<8).map { UInt8(truncatingIfNeeded: seconds >> (8 * (7 - $0))) }
        let l = (0..<4).map { UInt8(truncatingIfNeeded: lead >> (8 * (3 - $0))) }
        return UUID(uuid: (0x57, 0x4B, 0x41, 0x4C, s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7], l[0], l[1], l[2], l[3]))
    }
}

enum AlarmPlanner {
    static let leadTimes = [30, 20, 10]

    /// Entries that touch or overlap count as one shift, so nothing rings while already at work.
    static func shifts(from feed: ShiftFeed) -> [Shift] {
        var result: [Shift] = []
        for item in feed.items.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let last = result.last, item.start <= last.end {
                result[result.count - 1].end = max(last.end, item.end)
            } else {
                result.append(Shift(start: item.start, end: item.end))
            }
        }
        return result
    }

    /// Future alarms, soonest first.
    static func alarms(for shifts: [Shift], skipping skipped: Set<Date> = [], now: Date) -> [PlannedAlarm] {
        shifts
            .filter { !skipped.contains($0.start) }
            .flatMap { shift in
                leadTimes.map { PlannedAlarm(fireDate: shift.start.addingTimeInterval(TimeInterval(-$0 * 60)), minutesBefore: $0) }
            }
            .filter { $0.fireDate > now }
            .sorted { $0.fireDate < $1.fireDate }
    }

    /// What has to change to get from the alarms already set to the ones wanted.
    static func changes(existing: Set<UUID>, wanted: [PlannedAlarm]) -> (cancel: Set<UUID>, add: [PlannedAlarm]) {
        let wantedIDs = Set(wanted.map(\.id))
        return (existing.subtracting(wantedIDs), wanted.filter { !existing.contains($0.id) })
    }
}
