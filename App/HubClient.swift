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
        if status == 401 || status == 403 { throw HubError.refused }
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
}

/// The connection holds a key, so it lives in the keychain. It can be read
/// after the first unlock, because syncs also run while the iPhone is locked.
enum ConnectionStore {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "com.serrofis.workalarm", kSecAttrAccount: "connection",
    ]

    static func load() -> Connection? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Connection.self, from: data)
    }

    static func save(_ connection: Connection) -> Bool {
        guard let data = try? JSONEncoder().encode(connection) else { return false }
        SecItemDelete(query as CFDictionary)
        let item = query.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
