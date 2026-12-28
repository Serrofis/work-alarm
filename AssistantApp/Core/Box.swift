import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where the box is, and the key that lets this app in.
struct Connection: Codable, Equatable {
    var base: URL
    var token: String

    #if DEBUG
    private static let schemes = ["https", "http"]   // The UI test's stand-in for the box has no certificate.
    #else
    private static let schemes = ["https"]
    #endif
    private var isSafe: Bool { Self.schemes.contains(base.scheme?.lowercased() ?? "") && base.host?.isEmpty == false && !token.isEmpty }

    /// From the web calendar: boxassistant://connect?url=...&token=...
    init?(link: URL) {
        guard link.scheme?.lowercased() == "boxassistant", link.host?.lowercased() == "connect",
              let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
              let address = items.first(where: { $0.name == "url" })?.value, let base = URL(string: address),
              let token = items.first(where: { $0.name == "token" })?.value else { return nil }
        self.base = base
        self.token = token
        guard isSafe else { return nil }
    }

    /// From a copied widget key, of this app or of Work Alarm.
    init?(code: String) {
        guard let data = Data(base64Encoded: code, options: .ignoreUnknownCharacters),
              let access = try? JSONDecoder().decode(WidgetAccess.self, from: data), access.connection.isSafe else { return nil }
        self = access.connection
    }

    func request(_ method: String, _ parts: [String], body: [String: Any]? = nil, timeout: TimeInterval = 20) -> URLRequest {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        var address = base.absoluteString
        while address.hasSuffix("/") { address.removeLast() }
        address += "/api/cal/" + parts.map { $0.addingPercentEncoding(withAllowedCharacters: safe)! }.joined(separator: "/")
        var request = URLRequest(url: URL(string: address)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func assistant(_ method: String, _ part: String, body: [String: Any]? = nil, timeout: TimeInterval = 20) -> URLRequest {
        request(method, ["assistant", part], body: body, timeout: timeout)
    }

    var feed: URLRequest { assistant("GET", "feed", timeout: 10) }
    var talk: URLRequest { assistant("GET", "talk") }
    var sent: URLRequest { assistant("GET", "sent") }
    var about: URLRequest { assistant("GET", "about") }
    /// Starts a new conversation.
    var forgetTalk: URLRequest { assistant("DELETE", "talk") }
    /// He may search the web first.
    func say(_ text: String) -> URLRequest { assistant("POST", "talk", body: ["text": text], timeout: 95) }
    func change(_ changes: [String: Any]) -> URLRequest { assistant("PUT", "about", body: changes) }

    /// The box answers within 20 seconds, with "working" when he isn't done by then.
    /// - Parameter undone: what it added is gone again, so that it can be pressed once more.
    func press(_ button: String, card: String?, undone: Bool = false) -> URLRequest {
        var body: [String: Any] = ["button": button]
        if undone { body["undone"] = true }
        body["card"] = card
        return assistant("POST", "press", body: body, timeout: 25)
    }

    /// Adds the task or event he offered. Nil when his time can't be read.
    func add(_ wish: AssistantWish) -> URLRequest? {
        switch wish.type {
        case "event": wish.event.map { request("POST", ["calendars", "personal", "events"], body: $0) }
        case "task": request("POST", ["tasks"], body: ["title": wish.title, "due": wish.due])
        default: nil
        }
    }
    func remove(_ id: String, isEvent: Bool) -> URLRequest {
        request("DELETE", isEvent ? ["calendars", "personal", "events", id] : ["tasks", id])
    }
}

/// What the widgets need to ask the box on their own, because a free signing gives them no folder to share with the app.
struct WidgetAccess: Codable, Equatable {
    var connection: Connection
    var hidesNames: Bool?

    /// The key as text, to copy from the app into a widget.
    var code: String { ((try? JSONEncoder().encode(self)) ?? Data()).base64EncodedString() }
}
