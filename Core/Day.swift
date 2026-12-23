import Foundation

/// Day arithmetic and labels.
enum Day {
    /// A time such as "2026-12-23T07:00:00+02:00", with or without parts of a second. Read by hand,
    /// because a calendar has thousands of these and Foundation's reader is many times slower.
    static func instant(_ text: String) -> Date? {
        let bytes = Array(text.utf8)
        func number(_ from: Int, _ count: Int) -> Int? {
            guard from + count <= bytes.count else { return nil }
            var result = 0
            for byte in bytes[from..<from + count] {
                guard (48...57).contains(byte) else { return nil }
                result = result * 10 + Int(byte) - 48
            }
            return result
        }
        func sign(_ index: Int, _ character: Character) -> Bool { index < bytes.count && bytes[index] == character.asciiValue! }
        guard sign(4, "-"), sign(7, "-"), sign(10, "T"), sign(13, ":"), sign(16, ":"),
              let year = number(0, 4), let month = number(5, 2), (1...12).contains(month), let day = number(8, 2), (1...31).contains(day),
              let hour = number(11, 2), hour < 24, let minute = number(14, 2), minute < 60, let second = number(17, 2), second < 60 else { return nil }
        var index = 19, fraction = 0.0, place = 0.1
        if sign(index, ".") {
            index += 1
            while let digit = number(index, 1) {
                fraction += Double(digit) * place
                place /= 10
                index += 1
            }
        }
        var offset = 0
        if sign(index, "Z") {
            index += 1
        } else {
            guard sign(index, "+") || sign(index, "-"), sign(index + 3, ":"), let hours = number(index + 1, 2), let minutes = number(index + 4, 2) else { return nil }
            offset = (hours * 3600 + minutes * 60) * (sign(index, "-") ? -1 : 1)
            index += 6
        }
        guard index == bytes.count else { return nil }
        // Days since 1970, counting years from March so that a leap day comes last.
        let y = month > 2 ? year : year - 1, era = y / 400, yearOfEra = y - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let days = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
        return Date(timeIntervalSince1970: Double(days * 86_400 + hour * 3600 + minute * 60 + second - offset) + fraction)
    }

    static func key(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
        let year = String(parts.year!)
        return String(repeating: "0", count: max(0, 4 - year.count)) + year + "-" + two(parts.month!) + "-" + two(parts.day!)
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
        // The quick look first: hardly any title has the word at all.
        event.title.range(of: "shift", options: .caseInsensitive) != nil && event.title.range(of: #"\bshift\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Drops a rota shift on days when another calendar already shows an event called a shift.
    static func withoutDoubles(_ events: [CalendarEvent], _ calendar: Calendar) -> [CalendarEvent] {
        let shown = Set(events.filter { !$0.isRota && namesShift($0) }
            .map { key($0.start, calendar) })
        return events.filter { !($0.isShift && shown.contains(key($0.start, calendar))) }
    }
}
