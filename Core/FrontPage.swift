import Foundation

/// What the box answers at /api/cal/front: a little from the other web apps. A part it couldn't read is nil.
struct FrontPage: Codable, Equatable {
    struct Weather: Codable, Equatable {
        var now: Double
        var high: Double?
        var low: Double?
        /// meteo.gr's name for the sky, such as "PartlyCloudyD" by day or "PartlyCloudyN" by night.
        var code: String?
        var rainFrom: String?
        var sunset: String?
        var updated: String?
    }
    /// Last night, from the fitness app.
    struct Sleep: Codable, Equatable {
        var asleep: Int

        var label: String { "\(asleep / 60)h \(asleep % 60)m" }
    }
    struct Box: Codable, Equatable {
        var ok: Bool
        var down: Int?
    }
    struct Power: Codable, Equatable {
        var today: Double
        var currency: String?
    }
    struct Headline: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var site: String?
        var url: String?
        var at: String?
    }

    var weather: Weather?
    var steps: Int?
    var sleep: Sleep?
    var box: Box?
    var power: Power?
    var unreadMail: Int?
    var news: [Headline]?
    /// When the app or widget read this.
    var read: Date?

    /// Old weather, steps and status would mislead, so they are left out after a while.
    /// Last night's sleep holds for the day, and headlines keep.
    func fresh(at now: Date, _ calendar: Calendar) -> FrontPage {
        guard let read, now.timeIntervalSince(read) > 3 * 3600 else { return self }
        return FrontPage(sleep: calendar.isDate(read, inSameDayAs: now) ? sleep : nil, news: news)
    }
}

extension Day {
    /// The coming 24 hours laid over one day, for a dial that always looks ahead: what is left
    /// of today, and tomorrow up to this time.
    static func ahead(_ events: [CalendarEvent], now: Date, _ calendar: Calendar) -> [CalendarEvent] {
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let end = calendar.date(byAdding: .day, value: 1, to: now)!
        return events.filter { !$0.isAllDay }.flatMap { event -> [CalendarEvent] in
            var pieces: [CalendarEvent] = []
            if event.end > now && event.start < midnight { pieces.append(event) }
            if event.end > midnight && event.start < end {
                var tomorrow = event
                tomorrow.eventID += "+1"
                tomorrow.start = back(max(event.start, midnight), calendar)
                tomorrow.end = back(min(event.end, end), calendar)
                pieces.append(tomorrow)
            }
            return pieces
        }
    }

    static func ahead(_ alarms: [Date], now: Date, _ calendar: Calendar) -> [Date] {
        let end = calendar.date(byAdding: .day, value: 1, to: now)!
        return alarms.filter { $0 > now && $0 < end }.map { calendar.isDate($0, inSameDayAs: now) ? $0 : back($0, calendar) }
    }

    private static func back(_ date: Date, _ calendar: Calendar) -> Date { calendar.date(byAdding: .day, value: -1, to: date)! }
}

extension Snapshot {
    /// The next day both people are off, today included.
    func nextBothOff(from now: Date, _ calendar: Calendar) -> Date? {
        let today = Day.key(now, calendar)
        return bothOff.filter { $0 >= today }.min().flatMap { Day.date($0, calendar) }
    }

    /// The next things on the calendar. Days off aren't news here, and all-day events come after timed ones.
    func comingUp(after now: Date, _ calendar: Calendar) -> [CalendarEvent] {
        let end = calendar.date(byAdding: .day, value: 7, to: now)!
        return events.filter { $0.end > now && $0.start < end && !($0.isRota && $0.isAllDay) }
            .sorted { ($0.isAllDay ? 1 : 0, $0.start, $0.title) < ($1.isAllDay ? 1 : 0, $1.start, $1.title) }
    }
}
