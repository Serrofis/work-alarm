import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct HubCalendar: Codable, Equatable, Identifiable {
    var id: String
    var summary: String?
    var backgroundColor: String?
    var shared: Bool?

    var name: String { summary ?? id }
    /// The hub only lets the app change these two.
    var writable: Bool { id == HubCalendar.personal || id == HubCalendar.together }

    static let personal = "personal"
    static let together = "together"
}

/// One event, or one occurrence of a repeating event.
struct CalendarEvent: Codable, Equatable, Identifiable {
    var eventID: String
    var calendarID: String
    var title: String
    var location: String
    var notes: String
    var start: Date
    /// For all-day events, midnight after the last day.
    var end: Date
    var isAllDay: Bool
    var isRepeating: Bool

    var id: String { calendarID + "/" + eventID }
    var isRota: Bool { notes.hasPrefix("From EM Shifts sheet") }
    var isShift: Bool { isRota && !isAllDay }
    var isShared: Bool { calendarID == HubCalendar.together }

    /// Why the event can't be changed here, or nil when it can.
    var lockedReason: String? {
        if isRota { return "This comes from the EM Shifts sheet, so change it there." }
        if isRepeating { return "Repeating events can't be changed here yet." }
        if calendarID != HubCalendar.personal && calendarID != HubCalendar.together { return "This calendar is read-only here." }
        return nil
    }
}

struct TaskItem: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    /// "YYYY-MM-DD", or empty.
    var due: String
    var done: Bool
    var shared: Bool?
    var repeating: Bool?

    /// Open tasks by due date, undated last, then by title.
    static func ordered(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.sorted { a, b in
            if a.due != b.due { return a.due.isEmpty ? false : b.due.isEmpty ? true : a.due < b.due }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }
}

/// Turns the hub's Google-style JSON into events.
struct EventPage: Decodable {
    struct Moment: Decodable {
        var date: String?
        var dateTime: String?
    }
    struct Item: Decodable {
        var id: String
        var status: String?
        var summary: String?
        var location: String?
        var description: String?
        var start: Moment?
        var end: Moment?
        var recurringEventId: String?
    }
    var items: [Item]
    var nextPageToken: String?

    func events(calendarID: String, calendar: Calendar) -> [CalendarEvent] {
        items.compactMap { item in
            guard item.status != "cancelled", let from = item.start else { return nil }
            let allDay = from.dateTime == nil
            func date(_ moment: Moment?) -> Date? {
                if let text = moment?.dateTime { return Day.instant(text) }
                return moment?.date.flatMap { Day.date($0, calendar) }
            }
            guard let start = date(from) else { return nil }
            let fallback = allDay ? calendar.date(byAdding: .day, value: 1, to: start)! : start
            return CalendarEvent(eventID: item.id, calendarID: calendarID, title: item.summary ?? "",
                                 location: item.location ?? "", notes: item.description ?? "",
                                 start: start, end: max(date(item.end) ?? fallback, start), isAllDay: allDay,
                                 isRepeating: item.recurringEventId != nil)
        }
    }
}

struct EventDraft: Equatable {
    var title = ""
    var location = ""
    var notes = ""
    var start: Date
    var end: Date
    var isAllDay = false
    var calendarID = HubCalendar.personal

    /// `end` for an all-day draft is its last day; the hub wants the day after.
    func body(_ calendar: Calendar) -> [String: Any] {
        var body: [String: Any] = ["summary": title, "location": location, "description": notes]
        if isAllDay {
            let after = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end))!
            body["start"] = ["date": Day.key(start, calendar)]
            body["end"] = ["date": Day.key(after, calendar)]
        } else {
            let format = ISO8601DateFormatter()
            body["start"] = ["dateTime": format.string(from: start), "timeZone": calendar.timeZone.identifier]
            body["end"] = ["dateTime": format.string(from: end), "timeZone": calendar.timeZone.identifier]
        }
        return body
    }

    /// What the calendar will hold once the hub has it, to show until the next sync.
    func event(id: String, _ calendar: Calendar) -> CalendarEvent {
        CalendarEvent(eventID: id, calendarID: calendarID, title: title, location: location, notes: notes,
                      start: isAllDay ? calendar.startOfDay(for: start) : start,
                      end: isAllDay ? calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end))! : end,
                      isAllDay: isAllDay, isRepeating: false)
    }

    var isValid: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty && (isAllDay ? end >= start : end > start) }
}

/// The requests the app makes. Sending them is left to the app.
extension Connection {
    /// Path parts are escaped fully, because Google calendar IDs hold characters like ":" and "@".
    func request(_ method: String, _ parts: [String], query: [(String, String)] = [], body: [String: Any]? = nil, timeout: TimeInterval = 20) -> URLRequest {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        func escape(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: safe)! }
        var address = base.absoluteString
        while address.hasSuffix("/") { address.removeLast() }
        address += "/api/cal/" + parts.map(escape).joined(separator: "/")
        if !query.isEmpty { address += "?" + query.map { escape($0) + "=" + escape($1) }.joined(separator: "&") }

        var request = URLRequest(url: URL(string: address)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    var shifts: URLRequest { request("GET", ["shifts"]) }
    var calendars: URLRequest { request("GET", ["users", "me", "calendarList"]) }
    var tasks: URLRequest { request("GET", ["tasks"]) }
    var front: URLRequest { request("GET", ["front"]) }

    func events(_ calendarID: String, from: Date, to: Date, page: String? = nil) -> URLRequest {
        let format = ISO8601DateFormatter()
        var query = [("timeMin", format.string(from: from)), ("timeMax", format.string(from: to)),
                     ("singleEvents", "true"), ("orderBy", "startTime"), ("maxResults", "2500")]
        if let page { query.append(("pageToken", page)) }
        return request("GET", ["calendars", calendarID, "events"], query: query)
    }
    func daysOff(from: Date, to: Date) -> URLRequest {
        let format = ISO8601DateFormatter()
        return request("GET", ["daysoff"], query: [("timeMin", format.string(from: from)), ("timeMax", format.string(from: to))])
    }

    func addEvent(_ draft: EventDraft, _ calendar: Calendar) -> URLRequest {
        request("POST", ["calendars", draft.calendarID, "events"], body: draft.body(calendar))
    }
    func changeEvent(_ event: CalendarEvent, to draft: EventDraft, _ calendar: Calendar) -> URLRequest {
        request("PATCH", ["calendars", event.calendarID, "events", event.eventID], body: draft.body(calendar))
    }
    func deleteEvent(_ event: CalendarEvent) -> URLRequest { deleteEvent(calendarID: event.calendarID, eventID: event.eventID) }
    func deleteEvent(calendarID: String, eventID: String) -> URLRequest { request("DELETE", ["calendars", calendarID, "events", eventID]) }
    func addTask(title: String, due: String, done: Bool = false, shared: Bool) -> URLRequest {
        request("POST", ["tasks"], body: ["title": title, "due": due, "done": done, "shared": shared])
    }
    func changeTask(_ id: String, _ changes: [String: Any]) -> URLRequest {
        request("PATCH", ["tasks", id], body: changes)
    }
    func deleteTask(_ id: String) -> URLRequest { request("DELETE", ["tasks", id]) }
}
