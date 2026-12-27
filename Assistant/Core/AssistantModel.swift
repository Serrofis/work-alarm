import Foundation

// What the box answers about the assistant. Everything of his is kept apart from the calendar, so that he can move to an app of his own.

enum AssistantFace: String, Codable {
    case watch, read, report, sleep
    init(from decoder: Decoder) throws { self = AssistantFace(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .watch }
}

enum AssistantStyle: String, Codable, CaseIterable {
    case black, red
    init(from decoder: Decoder) throws { self = AssistantStyle(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .black }
}

struct AssistantButton: Codable, Hashable, Identifiable {
    var id: String
    var kind: String
    var label: String
    var title: String?
    var when: String?
    /// Whether what it adds has been added.
    var done: Bool?

    var isDone: Bool { done ?? false }
}

struct AssistantAnswer: Codable, Hashable {
    struct Row: Codable, Hashable {
        var title: String
        var detail: String?
        var add: AssistantButton?
    }
    var label = ""
    var text = ""
    var rows: [Row] = []
    var buttons: [AssistantButton] = []
    var sources: [String] = []
}

extension AssistantAnswer {
    enum CodingKeys: CodingKey { case label, text, rows, buttons, sources }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        label = try values.decodeIfPresent(String.self, forKey: .label) ?? ""
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
        rows = try values.decodeIfPresent([Row].self, forKey: .rows) ?? []
        buttons = try values.decodeIfPresent([AssistantButton].self, forKey: .buttons) ?? []
        sources = try values.decodeIfPresent([String].self, forKey: .sources) ?? []
    }

    /// Only web addresses with encryption, which open when they are tapped.
    var links: [URL] { sources.compactMap(URL.init(string:)).filter { $0.scheme?.lowercased() == "https" && $0.host?.isEmpty == false } }
}

/// One thing he noticed.
struct AssistantCard: Codable, Hashable, Identifiable {
    enum State: String, Codable {
        case open, working, answered
        init(from decoder: Decoder) throws { self = State(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .open }
    }
    var id: String
    var at: Date
    var until: Date?
    var state = State.open
    var label = ""
    var title = ""
    var detail = ""
    var why = ""
    var buttons: [AssistantButton] = []
    var answer: AssistantAnswer?
}

extension AssistantCard {
    enum CodingKeys: CodingKey { case id, at, until, state, label, title, detail, why, buttons, answer }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        at = try values.decode(Milliseconds.self, forKey: .at).date
        until = try values.decodeIfPresent(Milliseconds.self, forKey: .until)?.date
        state = try values.decodeIfPresent(State.self, forKey: .state) ?? .open
        label = try values.decodeIfPresent(String.self, forKey: .label) ?? ""
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? ""
        detail = try values.decodeIfPresent(String.self, forKey: .detail) ?? ""
        why = try values.decodeIfPresent(String.self, forKey: .why) ?? ""
        buttons = try values.decodeIfPresent([AssistantButton].self, forKey: .buttons) ?? []
        answer = try values.decodeIfPresent(AssistantAnswer.self, forKey: .answer)
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(Milliseconds(date: at), forKey: .at)
        try values.encodeIfPresent(until.map(Milliseconds.init), forKey: .until)
        try values.encode(state, forKey: .state)
        try values.encode(label, forKey: .label)
        try values.encode(title, forKey: .title)
        try values.encode(detail, forKey: .detail)
        try values.encode(why, forKey: .why)
        try values.encode(buttons, forKey: .buttons)
        try values.encodeIfPresent(answer, forKey: .answer)
    }

    func isOver(at now: Date) -> Bool { until.map { $0 <= now } ?? false }
    var shownAnswer: AssistantAnswer? { state == .answered ? answer : nil }
    /// Why he couldn't find out, when a card went back to how it was.
    var failure: String? { state == .open ? answer?.text : nil }

    /// The small line above.
    var heading: String {
        if let failure { return failure }
        if let answer = shownAnswer, !answer.label.isEmpty { return answer.label }
        return label
    }
    /// What it says in a few words.
    var headline: String {
        if state == .working { return "Looking" }
        guard let answer = shownAnswer else { return title }
        return answer.rows.first?.title ?? (answer.text.isEmpty ? title : answer.text)
    }

    func button(_ id: String) -> AssistantButton? {
        buttons.first { $0.id == id } ?? answer?.buttons.first { $0.id == id } ?? answer?.rows.compactMap(\.add).first { $0.id == id }
    }
    /// Every button, also those under and in the answer.
    mutating func change(_ button: String, _ change: (inout AssistantButton) -> Void) {
        for index in buttons.indices where buttons[index].id == button { change(&buttons[index]) }
        for index in (answer?.buttons ?? []).indices where answer?.buttons[index].id == button { change(&answer!.buttons[index]) }
        for index in (answer?.rows ?? []).indices where answer?.rows[index].add?.id == button { change(&answer!.rows[index].add!) }
    }

    /// Short enough for a live card, which can hold 4 KB with everything else on it.
    var trimmed: AssistantCard {
        var card = self
        card.label = String(label.prefix(40))
        card.title = String(title.prefix(40))
        card.detail = ""
        card.why = ""
        card.buttons = buttons.prefix(2).map(\.trimmed)
        if var answer {
            answer.label = String(answer.label.prefix(40))
            answer.text = answer.rows.isEmpty ? String(answer.text.prefix(160)) : ""
            answer.rows = answer.rows.prefix(2).map { .init(title: String($0.title.prefix(40)), detail: $0.detail.map { String($0.prefix(20)) }, add: $0.add?.trimmed) }
            answer.buttons = answer.buttons.prefix(2).map(\.trimmed)
            answer.sources = []
            card.answer = answer
        }
        return card
    }
}

extension AssistantButton {
    var trimmed: AssistantButton { AssistantButton(id: id, kind: kind, label: String(label.prefix(20)), done: done) }
}

/// The box writes times as milliseconds since 1970.
struct Milliseconds: Codable, Hashable {
    var date: Date
    init(date: Date) { self.date = date }
    init(from decoder: Decoder) throws { date = Date(timeIntervalSince1970: try decoder.singleValueContainer().decode(Double.self) / 1000) }
    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode((date.timeIntervalSince1970 * 1000).rounded())
    }
}

struct AssistantFeed: Codable, Equatable {
    struct Used: Codable, Equatable {
        var today: Int?
        var max: Int?
    }
    var at: Milliseconds?
    var looked: Milliseconds?
    var face = AssistantFace.watch
    var style = AssistantStyle.black
    var cards: [AssistantCard] = []
    var used: Used?
}

extension AssistantFeed {
    enum CodingKeys: CodingKey { case at, looked, face, style, cards, used }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        at = try values.decodeIfPresent(Milliseconds.self, forKey: .at)
        looked = try values.decodeIfPresent(Milliseconds.self, forKey: .looked)
        face = try values.decodeIfPresent(AssistantFace.self, forKey: .face) ?? .watch
        style = try values.decodeIfPresent(AssistantStyle.self, forKey: .style) ?? .black
        cards = try values.decode([AssistantCard].self, forKey: .cards)
        used = try values.decodeIfPresent(Used.self, forKey: .used)
    }

    func cards(at now: Date) -> [AssistantCard] { cards.filter { !$0.isOver(at: now) } }

    /// The one to show big: what he is looking up, then what he found, then the newest.
    func featured(at now: Date) -> AssistantCard? {
        let current = cards(at: now)
        return current.first { $0.state == .working } ?? current.first { $0.state == .answered } ?? current.first
    }

    /// Reading while he looks something up, and no news once all of it is old.
    func face(at now: Date) -> AssistantFace {
        let current = cards(at: now)
        if current.contains(where: { $0.state == .working }) { return .read }
        return current.isEmpty && face == .report ? .watch : face
    }
}

/// Something the app adds itself, after a tap.
struct AssistantWish: Codable, Equatable {
    var type: String
    var title: String
    var when: String?

    /// An hour long, or the whole day when there is no time. Nil when it can't be read.
    func event(_ calendar: Calendar) -> EventDraft? {
        guard type == "event", let when, let moment = Self.moment(when, calendar) else { return nil }
        return EventDraft(title: title, start: moment.date, end: moment.allDay ? moment.date : moment.date.addingTimeInterval(3600), isAllDay: moment.allDay)
    }

    /// His times are always those of Athens, wherever the iPhone is.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Athens") ?? .current
        return calendar
    }()

    /// The day a task is due, or empty.
    func due(_ calendar: Calendar) -> String { when.flatMap { Self.moment($0, calendar) }.map { Day.key($0.date, calendar) } ?? "" }

    /// A date alone, or a date and time.
    static func moment(_ text: String, _ calendar: Calendar) -> (date: Date, allDay: Bool)? {
        if text.count <= 10 { return Day.date(text, calendar).map { ($0, true) } }
        let parts = text.split(separator: "T")
        guard parts.count == 2, let day = Day.date(String(parts[0]), calendar) else { return nil }
        let clock = parts[1].split(separator: ":").prefix(2).compactMap { Int($0) }
        guard clock.count == 2, let date = calendar.date(bySettingHour: clock[0], minute: clock[1], second: 0, of: day) else { return nil }
        return (date, false)
    }
}

struct AssistantReply: Decodable {
    var reply: AssistantMessage?
    var card: AssistantCard?
    var wish: AssistantWish?
    enum CodingKeys: String, CodingKey { case reply, card, wish = "do" }
}

/// One line of the talk.
struct AssistantMessage: Decodable, Identifiable, Equatable {
    var id = UUID()
    var at: Date?
    var mine = false
    var answer = AssistantAnswer()
    var failed = false

    init(mine text: String, at: Date) {
        self.at = at
        mine = true
        answer.text = text
    }

    enum CodingKeys: CodingKey { case at, who, failed }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        at = try values.decodeIfPresent(Milliseconds.self, forKey: .at)?.date
        mine = try values.decodeIfPresent(String.self, forKey: .who) == "serr"
        failed = try values.decodeIfPresent(Bool.self, forKey: .failed) ?? false
        answer = try AssistantAnswer(from: decoder)
    }
}

/// What he knows, and what he may read.
struct AssistantAbout: Decodable, Equatable {
    var tell: [String] = []
    var never: [String] = []
    var read: [String: Bool] = [:]
    var quiet = true
    var perDay = 5
    var claudeMax = 120
    var style = AssistantStyle.black

    enum CodingKeys: CodingKey { case tell, never, read, quiet, perDay, claudeMax, style }
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tell = try values.decodeIfPresent([String].self, forKey: .tell) ?? []
        never = try values.decodeIfPresent([String].self, forKey: .never) ?? []
        read = try values.decodeIfPresent([String: Bool].self, forKey: .read) ?? [:]
        quiet = try values.decodeIfPresent(Bool.self, forKey: .quiet) ?? true
        perDay = try values.decodeIfPresent(Int.self, forKey: .perDay) ?? 5
        claudeMax = try values.decodeIfPresent(Int.self, forKey: .claudeMax) ?? 120
        style = try values.decodeIfPresent(AssistantStyle.self, forKey: .style) ?? .black
    }

    /// Only what differs, as the box wants it.
    func changes(from old: AssistantAbout) -> [String: Any] {
        var changes: [String: Any] = [:]
        if tell != old.tell { changes["tell"] = tell }
        if never != old.never { changes["never"] = never }
        let switched = read.filter { old.read[$0.key] != $0.value }
        if !switched.isEmpty { changes["read"] = switched }
        if quiet != old.quiet { changes["quiet"] = quiet }
        if perDay != old.perDay { changes["perDay"] = perDay }
        if claudeMax != old.claudeMax { changes["claudeMax"] = claudeMax }
        if style != old.style { changes["style"] = style.rawValue }
        return changes
    }
}

/// His place on the live card.
struct AssistantSpot: Codable, Hashable {
    var card: AssistantCard
    var style: AssistantStyle
    /// Set when the Lock Screen leaves out what things are called.
    var hidesNames = false

    var face: AssistantFace { card.state == .working ? .read : .report }
}
