import SwiftUI
import WidgetKit

/// Talks to him on the box, and keeps the last he said.
@MainActor
final class Assistant: ObservableObject {
    static let shared = Assistant()

    @Published private(set) var feed: AssistantFeed? { didSet { if feed != oldValue { save() } } }
    @Published private(set) var talk: [AssistantMessage] = []
    @Published private(set) var sent: [AssistantCard] = []
    @Published private(set) var about: AssistantAbout?
    @Published private(set) var thinking = false
    /// Buttons that are waiting for the box.
    @Published private(set) var pressing: Set<String> = []
    @Published var problem: String?

    private let defaults = UserDefaults.standard
    private var savingAbout: Task<Void, Never>?
    /// The last card with a pressed button, which stays on the live card.
    private var pressed: String?
    /// What was added after a tap, for Undo: the button, and the address of the task or event.
    private var made: [String: Made] { didSet { defaults.set(try? JSONEncoder().encode(made), forKey: "assistantMade") } }
    /// Cards that were on the live card when it was swiped away.
    private var swiped: [String] { didSet { defaults.set(swiped, forKey: "assistantSwiped") } }

    private struct Made: Codable {
        var isEvent: Bool
        var id: String
        var on: Date
    }

    private init() {
        made = defaults.data(forKey: "assistantMade").flatMap { try? JSONDecoder().decode([String: Made].self, from: $0) }?.filter { $0.value.on > .now.addingTimeInterval(-30 * 86_400) } ?? [:]
        swiped = defaults.stringArray(forKey: "assistantSwiped") ?? []
        feed = defaults.data(forKey: "assistantFeed").flatMap { try? JSONDecoder().decode(AssistantFeed.self, from: $0) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            feed = .demo
            talk = AssistantMessage.demo
            sent = AssistantFeed.demo.cards
            about = .demo
        }
        #endif
    }

    private var isDemo: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-demo")
        #else
        false
        #endif
    }
    private var connection: Connection? { Store.shared.connection.flatMap { $0.opensCalendar && !isDemo ? $0 : nil } }

    private func save() { defaults.set(try? JSONEncoder().encode(feed), forKey: "assistantFeed") }

    private func ask<Answer: Decodable>(_ type: Answer.Type, _ request: (Connection) -> URLRequest) async throws -> Answer {
        guard let connection else { throw HubError.notConnected }
        return try JSONDecoder().decode(type, from: await Hub.send(request(connection)))
    }

    // MARK: The live card and the widgets

    /// What he shows on the live card, if anything.
    var spot: AssistantSpot? {
        guard let feed, defaults.object(forKey: "assistantOnCard") as? Bool ?? true else { return nil }
        let current = feed.cards(at: .now).filter { !swiped.contains($0.id) }
        var left = feed
        left.cards = current
        guard let card = current.first(where: { $0.id == pressed }) ?? left.featured(at: .now) else { return nil }
        return AssistantSpot(card: card.trimmed, style: feed.style, hidesNames: Store.shared.settings.hidesNames ?? false)
    }

    func cardWasSwipedAway() { swiped = feed?.cards.map(\.id) ?? [] }

    var showsOnCard: Bool {
        get { defaults.object(forKey: "assistantOnCard") as? Bool ?? true }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: "assistantOnCard")
            Task { await Boards.shared.update() }
        }
    }

    /// Without an answer the last one stays.
    /// - Parameter byHand: asked for in Shortcuts, so that the live card may appear for him alone.
    func refresh(byHand: Bool = false) async {
        guard let new = try? await ask(AssistantFeed.self, \.assistantFeed) else { return }
        await take(new, byHand: byHand)
    }

    private func take(_ new: AssistantFeed, byHand: Bool = false) async {
        let old = feed
        feed = new
        let looksNew = old?.cards != new.cards || old?.face != new.face || old?.style != new.style
        if looksNew || byHand { await Boards.shared.update(byHand: byHand && spot != nil) }
        if looksNew { AssistantKind.reload() }
    }

    private func put(_ card: AssistantCard?, for id: String) async {
        guard var new = feed else { return }
        if let card, let index = new.cards.firstIndex(where: { $0.id == id }) { new.cards[index] = card } else if card == nil { new.cards.removeAll { $0.id == id } }
        await take(new)
    }

    // MARK: Buttons

    func press(_ button: String, card id: String?) async {
        let key = Self.key(button, id)
        guard pressing.insert(key).inserted else { return }
        defer { pressing.remove(key) }
        problem = nil
        let before = feed?.cards.first { $0.id == id }
        if var working = before, let kind = before?.button(button)?.kind, kind == "lookup" || kind == "think" {
            pressed = id
            working.state = .working
            await put(working, for: working.id)   // Shown at once, because he can take a while.
        } else if id != nil {
            pressed = id
        }
        do {
            let answer = try await ask(AssistantReply.self) { $0.pressAssistant(button, card: id) }
            if let id { await put(answer.card, for: id) } else if let reply = answer.reply { talk.append(reply) }
            if let wish = answer.wish { await add(wish, for: button, card: id) }
        } catch {
            if let id, let before { await put(before, for: id) }
            problem = self.text(error)
            await refresh()   // It may have worked, or have been pressed elsewhere.
        }
    }

    private static func key(_ button: String, _ card: String?) -> String { (card ?? "talk") + "/" + button }
    func isPressing(_ button: String, card: String?) -> Bool { pressing.contains(Self.key(button, card)) }
    func canUndo(_ button: String, card: String?) -> Bool { made[Self.key(button, card)] != nil }

    private struct Created: Decodable { var id: String }

    private func add(_ wish: AssistantWish, for button: String, card: String?) async {
        let calendar = AssistantWish.calendar
        do {
            let new: Made
            if wish.type == "event" {
                guard let draft = wish.event(calendar) else { throw HubError.answer("His time for \(wish.title) can't be read.") }
                new = Made(isEvent: true, id: try await ask(Created.self) { $0.addEvent(draft, calendar) }.id, on: .now)
            } else if wish.type == "task" {
                new = Made(isEvent: false, id: try await ask(Created.self) { $0.addTask(title: wish.title, due: wish.due(calendar), shared: false) }.id, on: .now)
            } else {
                throw HubError.answer("This version of the app can't add that.")
            }
            made[Self.key(button, card)] = new
            await mark(button, card, done: true)
            syncSoon()
        } catch {
            problem = "It wasn't added. \(self.text(error))"
            await tellUndone(button, card)
        }
    }

    func undo(_ button: String, card: String?) async {
        let key = Self.key(button, card)
        guard let old = made[key], let connection, pressing.insert(key).inserted else { return }
        defer { pressing.remove(key) }
        problem = nil
        do {
            try await Hub.send(old.isEvent ? connection.deleteEvent(calendarID: HubCalendar.personal, eventID: old.id) : connection.deleteTask(old.id))
            made[key] = nil
            await tellUndone(button, card)
            syncSoon()
        } catch {
            problem = "It couldn't be undone. \(self.text(error))"
        }
    }

    private func tellUndone(_ button: String, _ card: String?) async {
        await mark(button, card, done: false)
        _ = try? await ask(AssistantReply.self) { $0.pressAssistant(button, card: card, undone: true) }
        if card != nil { AssistantKind.reload() }
    }

    private func mark(_ button: String, _ card: String?, done: Bool) async {
        if let card {
            guard var changed = feed?.cards.first(where: { $0.id == card }) else { return }
            changed.change(button) { $0.done = done }
            await put(changed, for: card)
        } else {
            for message in talk.indices {
                for index in talk[message].answer.buttons.indices where talk[message].answer.buttons[index].id == button { talk[message].answer.buttons[index].done = done }
                for index in talk[message].answer.rows.indices where talk[message].answer.rows[index].add?.id == button { talk[message].answer.rows[index].add?.done = done }
            }
        }
    }

    /// Puts the new task or event on the screens, without anyone waiting for it.
    private func syncSoon() { Task { await Store.shared.sync() } }

    // MARK: His screens

    func say(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        problem = nil
        talk.append(AssistantMessage(mine: text, at: .now))
        thinking = true
        defer { thinking = false }
        do {
            if let reply = try await ask(AssistantReply.self, { $0.tellAssistant(text) }).reply { talk.append(reply) }
        } catch {
            problem = self.text(error)
        }
    }

    private struct Talk: Decodable { var talk: [AssistantMessage] }
    private struct Sent: Decodable { var sent: [AssistantCard] }

    func loadTalk() async {
        guard !thinking, !isDemo else { return }
        await load { let new = try await self.ask(Talk.self, \.assistantTalk).talk; if !self.thinking { self.talk = new } }
    }
    func loadSent() async { await load { self.sent = try await self.ask(Sent.self, \.assistantSent).sent } }
    func loadAbout() async { await load { self.about = try await self.ask(AssistantAbout.self, \.assistantAbout) } }

    private func load(_ work: () async throws -> Void) async {
        guard !isDemo else { return }
        problem = nil
        do { try await work() } catch is CancellationError {} catch let error as URLError where error.code == .cancelled {} catch { problem = text(error) }
    }

    /// Shown at once, and sent one after another.
    func change(_ edit: (inout AssistantAbout) -> Void) {
        guard let old = about else { return }
        var new = old
        edit(&new)
        let changes = new.changes(from: old)
        guard !changes.isEmpty else { return }
        about = new
        if new.style != old.style, var changed = feed {
            changed.style = new.style
            Task { await take(changed) }
        }
        let previous = savingAbout
        savingAbout = Task {
            await previous?.value
            guard let connection else { return }
            do {
                try await Hub.send(connection.changeAssistant(changes))
                problem = nil
            } catch {
                await loadAbout()
                problem = "That wasn't saved. \(self.text(error))"
            }
            if changes["style"] != nil { AssistantKind.reload() }
        }
    }

    private func text(_ error: Error) -> String {
        switch error {
        case HubError.answer where feed == nil: "He isn't answering yet. The box has to let the app in first."
        case let error as HubError: error.localizedDescription
        case is DecodingError: "He gave an answer this version of the app can't read."
        default: "He isn't answering. \(error.localizedDescription)"
        }
    }
}
