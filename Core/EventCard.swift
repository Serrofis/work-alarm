import Foundation

/// One live card on the Lock Screen: a countdown to an event, and then to its end.
struct EventCard: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case shift, event, shared, sleep }

    var id: String
    var kind: Kind
    /// Already without the name, when names are hidden.
    var title: String
    var start: Date
    var end: Date
    /// When the card appears.
    var opens: Date
    /// The place or the last alarm, and the weather.
    var before: [String] = []
    /// What comes after work.
    var after: String?
    var theme: Theme?
}

enum CardPlanner {
    /// iOS allows only a few live cards at a time, and waiting ones count too.
    static let limit = 4
    /// iOS ends a card by itself after eight hours, so a longer event stops taking a place then.
    static let longest: TimeInterval = 8 * 3600

    /// The next cards, soonest first. Events get theirs an hour before. A card makes a sound when it
    /// appears, so the one for work waits for the first alarm, and a shift without alarms gets none.
    /// Wind down comes an hour before bedtime, when an alarm rings the next morning.
    static func plan(events: [CalendarEvent], shifts: [Shift], leads: [Int], skipped: Set<Date>, alarmsOff: Set<Date>,
                     sleepHours: Double?, hidesNames: Bool, rainFrom: Date?, theme: Theme?, now: Date, _ calendar: Calendar) -> [EventCard] {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_GB")
        time.timeZone = calendar.timeZone
        time.dateFormat = "HH:mm"
        func name(_ event: CalendarEvent) -> String { hidesNames || event.title.isEmpty ? "Event" : event.title }
        func rain(_ end: Date) -> [String] {
            guard let rainFrom, calendar.isDate(rainFrom, inSameDayAs: now), calendar.isDate(end, inSameDayAs: now), rainFrom < end else { return [] }
            return [rainFrom <= now ? "Rain" : "Rain from " + time.string(from: rainFrom)]
        }

        let timed = Day.withoutDoubles(events, calendar).filter { event in
            // Work has its own cards, also when another calendar repeats the shift.
            !event.isAllDay && !event.isRota && !(Day.namesShift(event) && shifts.contains { calendar.isDate($0.start, inSameDayAs: event.start) })
        }
        var cards = timed.map { event in
            EventCard(id: event.id, kind: event.isShared ? .shared : .event, title: name(event), start: event.start, end: max(event.end, event.start),
                      opens: event.start.addingTimeInterval(-3600),
                      before: (hidesNames || event.location.isEmpty ? [] : [event.location]) + rain(event.end), theme: theme)
        }
        for shift in shifts {
            let alarms = AlarmPlanner.alarms(for: [shift], leads: leads, skipping: skipped, off: alarmsOff, now: .distantPast)
            guard let first = alarms.first, let last = alarms.last else { continue }
            let next = timed.filter { $0.start >= shift.end && calendar.isDate($0.start, inSameDayAs: shift.end) }.min { $0.start < $1.start }
            cards.append(EventCard(id: "shift/\(Int(shift.start.timeIntervalSince1970))", kind: .shift, title: "Work", start: shift.start, end: shift.end, opens: first.fireDate,
                                   before: ["Last alarm " + time.string(from: last.fireDate)] + rain(shift.end),
                                   after: next.map { name($0) + " at " + time.string(from: $0.start) }, theme: theme))

            guard let sleepHours else { continue }
            let bedtime = first.fireDate.addingTimeInterval(-sleepHours * 3600)
            // Not for later shifts, nor when the shift before runs into the evening.
            guard calendar.component(.hour, from: first.fireDate) < 12, !shifts.contains(where: { $0.end > bedtime.addingTimeInterval(-3600) && $0.start < first.fireDate }) else { continue }
            cards.append(EventCard(id: "sleep/\(Int(shift.start.timeIntervalSince1970))", kind: .sleep, title: "Sleep", start: bedtime, end: first.fireDate, opens: bedtime.addingTimeInterval(-3600),
                                   before: ["First alarm " + time.string(from: first.fireDate), String(format: "%g h of sleep", sleepHours)], theme: theme))
        }
        return Array(cards.filter { $0.end > now && $0.opens.addingTimeInterval(longest) > now }.sorted { ($0.opens, $0.id) < ($1.opens, $1.id) }.prefix(limit))
    }
}
