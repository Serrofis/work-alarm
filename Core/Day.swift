import Foundation

/// Day arithmetic and labels.
enum Day {
    static func instant(_ text: String) -> Date? {
        let format = ISO8601DateFormatter()
        if let date = format.date(from: text) { return date }
        format.formatOptions.insert(.withFractionalSeconds)
        return format.date(from: text)
    }

    static func key(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func date(_ key: String, _ calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// "today", "in 2d" or "3d late"; empty for no due date.
    static func dueLabel(_ due: String, now: Date, _ calendar: Calendar) -> String {
        guard let date = date(due, calendar) else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day!
        return days == 0 ? "today" : days > 0 ? "in \(days)d" : "\(-days)d late"
    }

    /// The Monday that starts the week of `date`.
    static func monday(_ date: Date, _ calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: start) + 5) % 7), to: start)!
    }

    /// The days of a month in rows of seven from Monday, with nil for the blanks.
    static func monthGrid(_ month: Date, _ calendar: Calendar) -> [Date?] {
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: month))!
        let blanks = (calendar.component(.weekday, from: first) + 5) % 7
        let days = calendar.range(of: .day, in: .month, for: first)!.count
        let cells: [Date?] = Array(repeating: nil, count: blanks) + (0..<days).map { calendar.date(byAdding: .day, value: $0, to: first) }
        return cells + Array(repeating: nil, count: (7 - cells.count % 7) % 7)
    }

    /// Events that touch the day, all-day ones first.
    static func events(_ events: [CalendarEvent], on day: Date, _ calendar: Calendar) -> [CalendarEvent] {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        return events
            .filter { $0.start < end && ($0.end > start || $0.start >= start) }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.title) < ($1.isAllDay ? 0 : 1, $1.start, $1.title) }
    }

    /// Where a stretch of time sits on the 24-hour dial, as fractions of the day. Nil when it isn't on this day.
    static func arc(from: Date, to: Date, on day: Date, _ calendar: Calendar) -> (Double, Double)? {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        guard from < end, to > start else { return nil }
        // Clock time rather than elapsed time, so the dial stays right when the clocks change.
        func fraction(_ date: Date) -> Double {
            if date <= start { return 0 }
            if date >= end { return 1 }
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return Double(parts.hour! * 60 + parts.minute!) / 1440
        }
        return (fraction(from), fraction(to))
    }

    /// Days marked off: all-day rota entries, and days without any rota entry between two shifts.
    static func daysOff(_ events: [CalendarEvent], _ calendar: Calendar) -> Set<String> {
        let rota = events.filter(\.isRota)
        let shifts = Set(rota.filter { !$0.isAllDay }.map { key($0.start, calendar) })
        var off = Set<String>()
        for entry in rota where entry.isAllDay {
            var day = entry.start
            while day < entry.end {
                off.insert(key(day, calendar))
                day = calendar.date(byAdding: .day, value: 1, to: day)!
            }
        }
        if let first = shifts.min(), let last = shifts.max(), var day = date(first, calendar) {
            while key(day, calendar) < last {
                if !shifts.contains(key(day, calendar)) { off.insert(key(day, calendar)) }
                day = calendar.date(byAdding: .day, value: 1, to: day)!
            }
        }
        return off.subtracting(shifts)
    }

    static func namesShift(_ event: CalendarEvent) -> Bool {
        event.title.range(of: #"\bshift\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Drops a rota shift on days when another calendar already shows an event called a shift.
    static func withoutDoubles(_ events: [CalendarEvent], _ calendar: Calendar) -> [CalendarEvent] {
        let shown = Set(events.filter { !$0.isRota && namesShift($0) }
            .map { key($0.start, calendar) })
        return events.filter { !($0.isShift && shown.contains(key($0.start, calendar))) }
    }
}
