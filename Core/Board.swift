import Foundation

/// Everything on the one live card. iOS piles up several cards of one app, so there is only ever this one, with blocks inside.
struct Board: Codable, Hashable {
    /// When the card appears, which may still be to come when it is drawn.
    var from: Date
    var events: [EventCard] = []
    var timers: [BoardTimer] = []
    var tasks: BoardList?
    var shopping: BoardList?
    var assistant: AssistantSpot?
    /// When something next starts or ends. iOS redraws the card then, once.
    var changes: Date?

    enum Part: Hashable, Identifiable {
        case event(EventCard), timer(BoardTimer), shopping(BoardList), tasks(BoardList), assistant(AssistantSpot)

        var id: String {
            switch self {
            case let .event(card): card.id
            case let .timer(timer): timer.id.uuidString
            case .shopping: "shopping"
            case .tasks: "tasks"
            case .assistant: "assistant"
            }
        }
    }

    /// No more fit in the 160 points that iOS gives a card.
    static let room = 4

    /// What to show: what is on now, then timers and lists, then what comes later. When there is too much,
    /// a second event or timer goes before a list does. The assistant stands below, and leaves room for three others, or one while he shows an answer.
    func parts(at now: Date) -> [Part] {
        let current = events.filter { $0.opens <= now && $0.end > now }.map(Part.event)
        let later = events.filter { $0.opens > now }.map(Part.event)
        let timers = timers.map(Part.timer)
        let lists = [shopping.map(Part.shopping), tasks.map(Part.tasks)].compactMap { $0 }
        var byWeight = Array(current.prefix(1))   // In steps, because one long sum is too much for the compiler.
        byWeight += timers.prefix(1)
        byWeight += lists
        byWeight += current.dropFirst()
        byWeight += timers.dropFirst()
        byWeight += later
        let spot = assistant(at: now)
        let kept = Set(byWeight.prefix(spot.map { $0.card.shownAnswer == nil ? Self.room - 1 : 1 } ?? Self.room))
        return (current + timers + lists + later).filter(kept.contains) + (spot.map { [.assistant($0)] } ?? [])
    }

    func assistant(at now: Date) -> AssistantSpot? {
        assistant.flatMap { $0.card.isOver(at: now) ? nil : $0 }
    }

    /// iOS refuses a card of more than 4 KB, which long Greek names can reach. What goes first is what wouldn't be seen.
    func fitted(limit: Int = 3600) -> Board {
        var board = self
        for (events, timers, items, letters) in [(3, 2, 6, 60), (3, 2, 4, 40), (2, 1, 2, 24)] {
            if let size = try? JSONEncoder().encode(board).count, size <= limit { break }
            func shorten(_ list: BoardList?) -> BoardList? {
                guard var list else { return nil }
                list.items = list.items.prefix(items).map { .init(id: $0.id, title: String($0.title.prefix(letters)), done: $0.done) }
                return list
            }
            board.events = board.events.prefix(events).map { card in
                var card = card
                card.title = String(card.title.prefix(letters))
                card.before = card.before.map { String($0.prefix(letters)) }
                return card
            }
            board.timers = Array(board.timers.prefix(timers))
            board.tasks = shorten(board.tasks)
            board.shopping = shorten(board.shopping)
        }
        return board
    }

    func nextChange(after now: Date) -> Date? {
        var changes = events.flatMap { [$0.start, $0.end] }
        changes += timers.map(\.rings)
        if let until = assistant?.card.until { changes.append(until) }
        return changes.filter { $0 > now }.min()
    }
}

struct BoardTimer: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var started: Date
    var rings: Date
}

struct BoardList: Codable, Hashable {
    struct Item: Codable, Hashable, Identifiable {
        var id: String
        var title: String
        var done = false
    }
    /// Only the first few, because the card has no room for more.
    var items: [Item]
    var left: Int
    /// Only tasks that are due, or all of them.
    var dueOnly = false
}

enum BoardPlanner {
    /// iOS updates a card for eight hours, and leaves it on the Lock Screen for another four.
    static let stays: TimeInterval = 12 * 3600

    /// Which events share a card. A next card can't push the last one away by itself, so it comes only when that one is gone.
    /// With `from`, the first group belongs to the card that is there already, and can be empty.
    static func groups(_ cards: [EventCard], from: Date?) -> [[EventCard]] {
        var groups: [[EventCard]] = from == nil ? [] : [[]], start = from
        for card in cards.sorted(by: { ($0.opens, $0.id) < ($1.opens, $1.id) }) {
            if let start, card.opens < start.addingTimeInterval(stays) {
                groups[groups.count - 1].append(card)
            } else {
                groups.append([card])
                start = card.opens
            }
        }
        return groups
    }
}
