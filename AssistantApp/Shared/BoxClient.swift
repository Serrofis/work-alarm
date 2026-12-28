import Foundation
import Security

enum BoxError: LocalizedError {
    case notConnected, refused, badLink, answer(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: "The app isn't connected to the box."
        case .refused: "The box no longer accepts this app. Connect it again."
        case .badLink: "That isn't a key for the box."
        case let .answer(text): text
        }
    }
}

enum Box {
    @discardableResult
    static func send(_ request: URLRequest) async throws -> Data {
        #if WIDGET
        var request = request
        request.timeoutInterval = 8   // A widget waits for this before it draws the last copy.
        #endif
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw BoxError.refused }
        guard (200..<300).contains(status) else { throw BoxError.answer(message(data) ?? "The box answered with error \(status).") }
        return data
    }

    /// The hub sends {error: {message}}, he sends {error: "text"}.
    private static func message(_ data: Data) -> String? {
        let error = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"]
        return error as? String ?? (error as? [String: Any])?["message"] as? String
    }
}

/// Keys live in the keychain. They can be read after the first unlock, because widgets also update while the iPhone is locked.
enum Keychain {
    /// `widgetKey` is written by the app and reaches the widgets only when the install shares the keychain between them. `pastedKey` is the widgets' own.
    enum Item: String { case connection, widgetKey, pastedKey }

    private static func query(_ item: Item) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.serrofis.assistant", kSecAttrAccount: item.rawValue]
    }

    static func load<Value: Decodable>(_ type: Value.Type, _ item: Item) -> Value? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query(item).merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    @discardableResult
    static func save(_ value: some Encodable, _ item: Item) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        SecItemDelete(query(item) as CFDictionary)
        let new = query(item).merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}
