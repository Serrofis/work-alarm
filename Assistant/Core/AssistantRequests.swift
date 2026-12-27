import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension Connection {
    private func assistant(_ method: String, _ part: String, body: [String: Any]? = nil, timeout: TimeInterval = 20) -> URLRequest {
        request(method, ["assistant", part], body: body, timeout: timeout)
    }

    /// Short, because the alarms and widgets don't wait for him.
    var assistantFeed: URLRequest { assistant("GET", "feed", timeout: 10) }
    var assistantTalk: URLRequest { assistant("GET", "talk") }
    var assistantSent: URLRequest { assistant("GET", "sent") }
    var assistantAbout: URLRequest { assistant("GET", "about") }

    /// The box answers within 20 seconds, with "working" when he isn't done by then.
    /// - Parameter undone: what it added is gone again, so that it can be pressed once more.
    func pressAssistant(_ button: String, card: String?, undone: Bool = false) -> URLRequest {
        var body: [String: Any] = ["button": button]
        if undone { body["undone"] = true }
        body["card"] = card
        return assistant("POST", "press", body: body, timeout: 25)
    }
    /// He may search the web first.
    func tellAssistant(_ text: String) -> URLRequest { assistant("POST", "talk", body: ["text": text], timeout: 75) }
    func changeAssistant(_ changes: [String: Any]) -> URLRequest { assistant("PUT", "about", body: changes) }
}
