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

    /// Reads everything. Whatever can't be read keeps its copy from `old`.
    static func read(_ connection: Connection, _ window: Range<Date>, after old: Snapshot) async -> (snapshot: Snapshot, problems: [String]) {
        var problems: [String] = []
        var next = old
        do {
            let feed = try ShiftFeed.decode(await send(connection.shifts))
            next.shifts = AlarmPlanner.shifts(from: feed)
            next.sheetRead = feed.updated
            next.saved = .now
        } catch {
            problems.append(error.localizedDescription)
        }
        guard connection.opensCalendar else { return (next, problems) }
        // Extras: without them the last copy stays, and nothing needs saying.
        let front = Task { try JSONDecoder().decode(FrontPage.self, from: await send(connection.front)) }
        do {
            let listed = try await list(HubCalendar.self, connection.calendars)
            next.take(calendars: listed, now: .now)
            // All at once. Plain tasks rather than a task group, which crashed in optimised builds.
            let readings = listed.map { item in
                (item, Task { try await events(connection, calendarID: item.id, from: window.lowerBound, to: window.upperBound) })
            }
            var found = old.events.filter { next.missing?[$0.calendarID] != nil }
            for (item, reading) in readings {
                do {
                    found += try await reading.value
                } catch {
                    found += old.events.filter { $0.calendarID == item.id }
                    problems.append("\(item.name) couldn't be read, so it shows the last copy.")
                }
            }
            next.events = found
            next.tasks = try await list(TaskItem.self, connection.tasks)
            struct Both: Decodable { var both: [String] }
            next.bothOff = try JSONDecoder().decode(Both.self, from: await send(connection.daysOff(from: window.lowerBound, to: window.upperBound))).both
        } catch {
            problems.append(error.localizedDescription)
        }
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
