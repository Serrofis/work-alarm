import Foundation
import Security

enum HubError: LocalizedError {
    case notConnected, alarmAccess, refused, badLink, answer(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: "Open the web calendar on this iPhone and tap Connect iPhone app in its menu."
        case .alarmAccess: "Allow alarms for this app in Settings. Without that, nothing will ring."
        case .refused: "The box no longer accepts this app. Connect it again from the web calendar's menu."
        case .badLink: "That connect link isn't valid. Make a new one in the web calendar's menu."
        case let .answer(text): text
        }
    }
}

private struct ItemList<Item: Decodable>: Decodable { var items: [Item] }

enum Hub {
    @discardableResult
    static func send(_ request: URLRequest) async throws -> Data {
        #if WIDGET
        var request = request
        request.timeoutInterval = 8   // A widget waits for this before it draws the last copy.
        #endif
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw HubError.refused }
        guard (200..<300).contains(status) else { throw HubError.answer(message(data) ?? "The box answered with error \(status).") }
        return data
    }

    /// The calendar sends {error: {message}}, the rest of the hub {error: "text"}.
    private static func message(_ data: Data) -> String? {
        let error = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"]
        return error as? String ?? (error as? [String: Any])?["message"] as? String
    }

    static func list<Item: Decodable>(_ type: Item.Type, _ request: URLRequest) async throws -> [Item] {
        try JSONDecoder().decode(ItemList<Item>.self, from: await send(request)).items
    }

    static func events(_ connection: Connection, calendarID: String, from: Date, to: Date) async throws -> [CalendarEvent] {
        var result: [CalendarEvent] = [], token: String?
        repeat {
            let data = try await send(connection.events(calendarID, from: from, to: to, page: token))
            let page = try JSONDecoder().decode(EventPage.self, from: data)
            result += page.events(calendarID: calendarID, calendar: .current)
            token = page.nextPageToken
        } while token != nil
        return result
    }

    /// Reads everything, all at once, so that it takes as long as the slowest part and not as all of them together.
    /// Whatever can't be read keeps its copy from `old`.
    static func read(_ connection: Connection, _ window: Range<Date>, after old: Snapshot) async -> (snapshot: Snapshot, problems: [String]) {
        var problems: [String] = []
        var next = old
        // Plain tasks rather than a task group, which crashed in optimised builds.
        func reading(_ id: String) -> Task<[CalendarEvent], Error> {
            Task { try await events(connection, calendarID: id, from: window.lowerBound, to: window.upperBound) }
        }
        struct Both: Decodable { var both: [String] }
        let shifts = Task { try ShiftFeed.decode(await send(connection.shifts)) }
        let calendar = connection.opensCalendar
        let calendars = calendar ? Task { try await list(HubCalendar.self, connection.calendars) } : nil
        let tasks = calendar ? Task { try await list(TaskItem.self, connection.tasks) } : nil
        let daysOff = calendar ? Task { try JSONDecoder().decode(Both.self, from: await send(connection.daysOff(from: window.lowerBound, to: window.upperBound))).both } : nil
        let front = calendar ? Task { try JSONDecoder().decode(FrontPage.self, from: await send(connection.front)) } : nil
        // The calendars known from last time needn't wait for the new list.
        var readings: [String: Task<[CalendarEvent], Error>] = [:]
        if calendar { for item in old.calendars where old.missing?[item.id] == nil { readings[item.id] = reading(item.id) } }

        do {
            let feed = try await shifts.value
            next.shifts = AlarmPlanner.shifts(from: feed)
            next.sheetRead = feed.updated
            next.saved = .now
        } catch {
            problems.append(error.localizedDescription)
        }
        guard let calendars, let tasks, let daysOff, let front else { return (next, problems) }
        do {
            let listed = try await calendars.value
            next.take(calendars: listed, now: .now)
            let ids = Set(listed.map(\.id))
            for (id, reading) in readings where !ids.contains(id) { reading.cancel() }
            for item in listed where readings[item.id] == nil { readings[item.id] = reading(item.id) }
            var found = old.events.filter { next.missing?[$0.calendarID] != nil }
            for item in listed {
                do {
                    found += try await readings[item.id]!.value
                } catch {
                    found += old.events.filter { $0.calendarID == item.id }
                    problems.append("\(item.name) couldn't be read, so it shows the last copy.")
                }
            }
            next.events = found
        } catch {
            for reading in readings.values { reading.cancel() }
            problems.append(error.localizedDescription)
        }
        do { next.tasks = try await tasks.value } catch { problems.append(error.localizedDescription) }
        do { next.bothOff = try await daysOff.value } catch { problems.append(error.localizedDescription) }
        // Extras: without them the last copy stays, and nothing needs saying.
        if var found = try? await front.value {
            found.read = .now
            next.front = found
        }
        return (next, problems)
    }
}

/// Keys live in the keychain. They can be read after the first unlock,
/// because syncs and widgets also run while the iPhone is locked.
enum Keychain {
    /// `widgetKey` is written by the app and reaches the widgets only when the install shares the keychain
    /// between them. `pastedKey` is the widgets' own.
    enum Item: String { case connection, widgetKey, pastedKey }

    private static func query(_ item: Item) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.serrofis.workalarm", kSecAttrAccount: item.rawValue]
    }

    static func load<Value: Decodable>(_ type: Value.Type, _ item: Item) -> Value? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query(item).merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save(_ value: some Encodable, _ item: Item) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        SecItemDelete(query(item) as CFDictionary)
        let new = query(item).merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}
