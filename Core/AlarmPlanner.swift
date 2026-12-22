import Foundation

/// One stretch of work.
struct Shift: Identifiable, Equatable, Codable {
    var start: Date
    var end: Date
    var id: Date { start }
}

struct PlannedAlarm: Identifiable, Equatable, Codable {
    var fireDate: Date
    var minutesBefore: Int
    var shiftStart: Date { fireDate.addingTimeInterval(TimeInterval(minutesBefore * 60)) }

    /// The same time and lead always give the same ID, so a re-sync can tell
    /// which alarms are already set without keeping its own list. The first four bytes
    /// change when the alarms themselves do, so that those already set are replaced.
    var id: UUID {
        let seconds = UInt64(bitPattern: Int64(fireDate.timeIntervalSince1970.rounded()))
        let lead = UInt64(minutesBefore)
        let s = (0..<8).map { UInt8(truncatingIfNeeded: seconds >> (8 * (7 - $0))) }
        let l = (0..<4).map { UInt8(truncatingIfNeeded: lead >> (8 * (3 - $0))) }
        return UUID(uuid: (0x57, 0x4B, 0x41, 0x4D, s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7], l[0], l[1], l[2], l[3]))
    }
}

enum AlarmPlanner {
    static let usualLeads = [30, 20, 10]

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
    /// - Parameters:
    ///   - leads: how many minutes before the start to ring.
    ///   - skipped: starts of shifts that shouldn't ring at all.
    ///   - off: times of single alarms that are switched off.
    static func alarms(for shifts: [Shift], leads: [Int] = usualLeads, skipping skipped: Set<Date> = [], off: Set<Date> = [], now: Date) -> [PlannedAlarm] {
        shifts
            .filter { !skipped.contains($0.start) }
            .flatMap { shift in
                leads.map { PlannedAlarm(fireDate: shift.start.addingTimeInterval(TimeInterval(-$0 * 60)), minutesBefore: $0) }
            }
            .filter { $0.fireDate > now && !off.contains($0.fireDate) }
            .sorted { $0.fireDate < $1.fireDate }
    }

    /// What a new reading of the sheet changed, in words. Only days that both readings cover are
    /// compared, so days coming into view at the far end aren't reported as new shifts.
    static func differences(from old: [Shift], to new: [Shift], oldEnd: Date, now: Date, _ calendar: Calendar) -> [String] {
        func byDay(_ shifts: [Shift]) -> [String: Shift] {
            Dictionary(shifts.filter { $0.start > now && $0.start < oldEnd }.map { (Day.key($0.start, calendar), $0) }) { first, _ in first }
        }
        let before = byDay(old), after = byDay(new)
        let day = DateFormatter(), time = DateFormatter()
        for format in [day, time] {
            format.locale = Locale(identifier: "en_GB")
            format.timeZone = calendar.timeZone
        }
        day.dateFormat = "EEE d MMM"
        time.dateFormat = "HH:mm"
        func hours(_ shift: Shift) -> String { time.string(from: shift.start) + "–" + time.string(from: shift.end) }

        return Set(before.keys).union(after.keys).sorted().compactMap { key in
            switch (before[key], after[key]) {
            case let (old?, new?) where old != new: return "\(day.string(from: new.start)): now \(hours(new)), was \(hours(old))"
            case let (old?, nil): return "\(day.string(from: old.start)): shift removed, was \(hours(old))"
            case let (nil, new?): return "\(day.string(from: new.start)): new shift \(hours(new))"
            default: return nil
            }
        }
    }

    /// Hours of the shifts that start in a stretch of time.
    static func hours(_ events: [CalendarEvent], from: Date, to: Date) -> Double {
        events.filter { $0.isShift && $0.start >= from && $0.start < to }
            .reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 3600 }
    }

    /// What has to change to get from the alarms already set to the ones wanted.
    static func changes(existing: Set<UUID>, wanted: [PlannedAlarm]) -> (cancel: Set<UUID>, add: [PlannedAlarm]) {
        let wantedIDs = Set(wanted.map(\.id))
        return (existing.subtracting(wantedIDs), wanted.filter { !existing.contains($0.id) })
    }
}
