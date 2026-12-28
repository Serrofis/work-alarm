import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Everything on the one live card. iOS piles up several cards of one app, so there is only this one:
/// a block with him and Talk, and below it one more thing when there is room.
struct LiveCard: Codable, Hashable {
    /// The last thing he answered in the talk.
    struct Reply: Codable, Hashable {
        var asked: String
        var text: String
        var at: Date
        var button: AssistantButton?
    }

    enum Main: Hashable { case home, thinking(String), reply(Reply), thing(AssistantCard) }

    var style = AssistantStyle.black
    /// Set when the Lock Screen leaves out what things say.
    var hidesNames = false
    var reply: Reply?
    /// What was just asked, while he looks for the answer.
    var asked: String?
    var askedAt: Date?
    var things: [AssistantCard] = []
    /// When something on it is over. iOS draws the card again then, once.
    var changes: Date?

    /// An answer makes room for other things after this.
    static let replyStays: TimeInterval = 30 * 60
    /// Longer than he ever takes, so by then the answer has come while the app was closed.
    static let longestThought: TimeInterval = 100

    func main(at now: Date) -> Main {
        if let asked, let askedAt, askedAt.addingTimeInterval(Self.longestThought) > now { return .thinking(asked) }
        if let reply = liveReply(at: now) { return .reply(reply) }
        return current(at: now).first.map(Main.thing) ?? .home
    }

    /// The thing below the main block.
    func second(at now: Date) -> AssistantCard? {
        let current = current(at: now)
        if case .thing = main(at: now) { return current.dropFirst().first }
        return current.first
    }

    /// Of the 160 points iOS gives a card.
    static func height(of main: Main, alone: Bool = false) -> CGFloat {
        switch main {
        case .home, .thinking: 94
        case .reply: alone ? 150 : 118
        case let .thing(card): card.shownAnswer == nil ? 94 : 118
        }
    }

    private func current(at now: Date) -> [AssistantCard] { things.filter { !$0.isOver(at: now) } }
    private func liveReply(at now: Date) -> Reply? { reply.flatMap { $0.at.addingTimeInterval(Self.replyStays) > now ? $0 : nil } }

    func nextChange(after now: Date) -> Date? {
        var changes = things.compactMap(\.until) + things.compactMap(\.countTo)
        if let reply { changes.append(reply.at.addingTimeInterval(Self.replyStays)) }
        if let askedAt { changes.append(askedAt.addingTimeInterval(Self.longestThought)) }
        return changes.filter { $0 > now }.min()
    }

    /// iOS refuses more than 4 KB, which long Greek texts can reach. Then the second thing goes.
    init(style: AssistantStyle = .black, hidesNames: Bool = false, reply: Reply? = nil, asked: String? = nil, askedAt: Date? = nil, things: [AssistantCard] = [], now: Date) {
        self.style = style
        self.hidesNames = hidesNames
        self.reply = reply.map { Reply(asked: String($0.asked.prefix(60)), text: String($0.text.prefix(170)), at: $0.at, button: $0.button?.trimmed) }
        self.asked = asked.map { String($0.prefix(60)) }
        self.askedAt = askedAt
        self.things = things.prefix(2).map(\.trimmed)
        if let size = try? JSONEncoder().encode(self).count, size > 3600 { self.things = Array(self.things.prefix(1)) }
        changes = nextChange(after: now)
    }
}
