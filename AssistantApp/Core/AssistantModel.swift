import Foundation

// What the box answers about the assistant.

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
    /// The answer in a sentence or two, for the live card.
    var short: String?
}

extension AssistantAnswer {
    enum CodingKeys: CodingKey { case label, text, rows, buttons, sources, short }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        label = try values.decodeIfPresent(String.self, forKey: .label) ?? ""
        text = try values.decodeIfPresent(String.self, forKey: .text) ?? ""
        rows = try values.decodeIfPresent([Row].self, forKey: .rows) ?? []
        buttons = try values.decodeIfPresent([AssistantButton].self, forKey: .buttons) ?? []
        sources = try values.decodeIfPresent([String].self, forKey: .sources) ?? []
        short = try values.decodeIfPresent(String.self, forKey: .short)
    }

    /// Only web addresses with encryption, which open when they are tapped.
    var links: [URL] { sources.compactMap(URL.init(string:)).filter { $0.scheme?.lowercased() == "https" && $0.host?.isEmpty == false } }
}

/// One thing he noticed, or keeps on the live card because he was asked to.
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
    /// Asked for in the talk, such as where the car is.
    var pinned = false
    /// What it counts down to, such as a train.
    var countTo: Date?
}

extension AssistantCard {
    enum CodingKeys: CodingKey { case id, at, until, state, label, title, detail, why, buttons, answer, pinned, countTo }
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
        pinned = try values.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        countTo = try values.decodeIfPresent(Milliseconds.self, forKey: .countTo)?.date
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
        if pinned { try values.encode(true, forKey: .pinned) }
        try values.encodeIfPresent(countTo.map(Milliseconds.init), forKey: .countTo)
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
        card.detail = pinned ? String(detail.prefix(40)) : ""
        card.why = ""
        card.buttons = buttons.prefix(2).map(\.trimmed)
        if var answer {
            answer.label = String(answer.label.prefix(40))
            answer.text = answer.rows.isEmpty ? String(answer.text.prefix(160)) : ""
            answer.rows = answer.rows.prefix(2).map { .init(title: String($0.title.prefix(40)), detail: $0.detail.map { String($0.prefix(20)) }, add: $0.add?.trimmed) }
            answer.buttons = answer.buttons.prefix(2).map(\.trimmed)
            answer.sources = []
            answer.short = nil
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
    /// What he thinks belongs on the live card now, most important first. Nil from a box that doesn't choose yet.
    var show: [String]?
}

extension AssistantFeed {
    enum CodingKeys: CodingKey { case at, looked, face, style, cards, used, show }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        at = try values.decodeIfPresent(Milliseconds.self, forKey: .at)
        looked = try values.decodeIfPresent(Milliseconds.self, forKey: .looked)
        face = try values.decodeIfPresent(AssistantFace.self, forKey: .face) ?? .watch
        style = try values.decodeIfPresent(AssistantStyle.self, forKey: .style) ?? .black
        cards = try values.decode([AssistantCard].self, forKey: .cards)
        used = try values.decodeIfPresent(Used.self, forKey: .used)
        show = try values.decodeIfPresent([String].self, forKey: .show)
    }

    func cards(at now: Date) -> [AssistantCard] { cards.filter { !$0.isOver(at: now) } }

    /// The one to show big: what he is looking up, then what he found, then the newest.
    func featured(at now: Date) -> AssistantCard? {
        let current = cards(at: now)
        return current.first { $0.state == .working } ?? current.first { $0.state == .answered } ?? current.first
    }

    /// What goes on the live card, in his order. What was asked for there always does, and so does a card whose button was just pressed.
    func chosen(at now: Date, pressed: String?) -> [AssistantCard] {
        let current = cards(at: now)
        guard let show else { return featured(at: now).map { [$0] } ?? [] }
        var ids = [pressed].compactMap { $0 } + current.filter { $0.state == .working }.map(\.id)
        ids += show + current.filter(\.pinned).map(\.id)
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }.compactMap { id in current.first { $0.id == id } }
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

    /// His times are always those of Athens, wherever the iPhone is.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Athens") ?? .current
        return calendar
    }()

    /// What the box's calendar wants for it: an hour long, or the whole day when there is no time. Nil when it can't be read.
    var event: [String: Any]? {
        guard type == "event", let when, let moment = Self.moment(when) else { return nil }
        if moment.allDay {
            let after = Self.calendar.date(byAdding: .day, value: 1, to: moment.date)!
            return ["summary": title, "start": ["date": Self.key(moment.date)], "end": ["date": Self.key(after)]]
        }
        let format = ISO8601DateFormatter(), zone = Self.calendar.timeZone.identifier
        return ["summary": title, "start": ["dateTime": format.string(from: moment.date), "timeZone": zone],
                "end": ["dateTime": format.string(from: moment.date.addingTimeInterval(3600)), "timeZone": zone]]
    }

    /// The day a task is due, or empty.
    var due: String { when.flatMap(Self.moment).map { Self.key($0.date) } ?? "" }

    static func key(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    /// A date alone, or a date and time.
    static func moment(_ text: String) -> (date: Date, allDay: Bool)? {
        let halves = text.split(separator: "T", omittingEmptySubsequences: false)
        let day = halves[0].split(separator: "-").compactMap { Int($0) }
        guard halves.count <= 2, day.count == 3 else { return nil }
        var parts = DateComponents(year: day[0], month: day[1], day: day[2])
        if halves.count == 2 {
            let clock = halves[1].split(separator: ":").prefix(2).compactMap { Int($0) }
            guard clock.count == 2, 0..<24 ~= clock[0], 0..<60 ~= clock[1] else { return nil }
            parts.hour = clock[0]
            parts.minute = clock[1]
        }
        guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { return nil }
        return (date, halves.count == 1)
    }
}

struct AssistantReply: Decodable {
    var reply: AssistantMessage?
    var card: AssistantCard?
    var wish: AssistantWish?
    /// All of them, when the talk changed what is on the live card.
    var cards: [AssistantCard]?
    var show: [String]?

    private struct Changes: Decodable {
        var cards: [AssistantCard]?
        var show: [String]?
    }
    enum CodingKeys: String, CodingKey { case reply, card, wish = "do" }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        reply = try values.decodeIfPresent(AssistantMessage.self, forKey: .reply)
        card = try values.decodeIfPresent(AssistantCard.self, forKey: .card)
        wish = try values.decodeIfPresent(AssistantWish.self, forKey: .wish)
        let changes = try values.decodeIfPresent(Changes.self, forKey: .reply)
        cards = changes?.cards
        show = changes?.show
    }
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
