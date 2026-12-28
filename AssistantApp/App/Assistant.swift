import SwiftUI
import UIKit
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
    @Published private(set) var connection: Connection?

    private let defaults = UserDefaults.standard
    private var savingAbout: Task<Void, Never>?
    /// The last card with a pressed button, which goes first on the live card.
    private var pressed: String?
    /// His last answer, for the live card.
    private var reply: LiveCard.Reply? { didSet { defaults.set(try? JSONEncoder().encode(reply), forKey: "reply") } }
    private var asked: (text: String, at: Date)?
    /// What was added after a tap, for Undo: the button, and the address of the task or event.
    private var made: [String: Made] { didSet { defaults.set(try? JSONEncoder().encode(made), forKey: "assistantMade") } }

    private struct Made: Codable {
        var isEvent: Bool
        var id: String
        var on: Date
    }

    private init() {
        made = defaults.data(forKey: "assistantMade").flatMap { try? JSONDecoder().decode([String: Made].self, from: $0) }?.filter { $0.value.on > .now.addingTimeInterval(-30 * 86_400) } ?? [:]
        reply = defaults.data(forKey: "reply").flatMap { try? JSONDecoder().decode(LiveCard.Reply.self, from: $0) }
        connection = Keychain.load(Connection.self, .connection)
        feed = defaults.data(forKey: "assistantFeed").flatMap { try? JSONDecoder().decode(AssistantFeed.self, from: $0) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            feed = .demo
            talk = AssistantMessage.demo
            sent = AssistantFeed.demo.cards
            about = .demo
            connection = Connection(link: URL(string: "boxassistant://connect?url=https%3A%2F%2Fexample.com&token=demo")!)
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

    private func save() { defaults.set(try? JSONEncoder().encode(feed), forKey: "assistantFeed") }

    private func ask<Answer: Decodable>(_ type: Answer.Type, _ request: (Connection) -> URLRequest) async throws -> Answer {
        guard let connection, !isDemo else { throw BoxError.notConnected }
        return try JSONDecoder().decode(type, from: await Box.send(request(connection)))
    }

    // MARK: Connecting

    /// With the web calendar's link, or a pasted key.
    func connect(_ new: Connection?) async {
        guard let new else { return problem = BoxError.badLink.localizedDescription }
        // A link from anywhere could otherwise send the talk to someone else's address.
        if let connection, connection.base.host() != new.base.host() { return problem = "This app is connected to another address. Delete the app first to change that." }
        problem = nil
        do {
            feed = try JSONDecoder().decode(AssistantFeed.self, from: await Box.send(new.feed))
        } catch {
            return problem = text(error)
        }
        guard Keychain.save(new, .connection) else { return problem = "The key couldn't be kept in the iPhone's keychain." }
        connection = new
        shareKey()
        await LiveCards.shared.update(appears: true)
        await loadTalk()
    }

    /// For the widgets, which ask the box themselves.
    var widgetAccess: WidgetAccess? { connection.map { WidgetAccess(connection: $0, hidesNames: hidesNames) } }
    private func shareKey() {
        if let widgetAccess, !isDemo { Keychain.save(widgetAccess, .widgetKey) }
        AssistantKind.reload()
    }

    // MARK: The live card and the widgets

    var liveCard: LiveCard {
        LiveCard(style: feed?.style ?? .black, hidesNames: hidesNames, reply: reply, asked: asked?.text, askedAt: asked?.at,
                 things: feed?.chosen(at: .now, pressed: pressed) ?? [], now: .now)
    }

    /// Leaves out what things say on the Lock Screen.
    var hidesNames: Bool {
        get { defaults.bool(forKey: "hidesNames") }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: "hidesNames")
            shareKey()
            Task { await LiveCards.shared.update() }
        }
    }

    var showsLiveCard: Bool {
        get { defaults.object(forKey: "liveCard") as? Bool ?? true }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: "liveCard")
            Task { await LiveCards.shared.update(appears: true) }
        }
    }

    /// Without an answer the last one stays.
    /// - Parameter appears: the live card may come back if it isn't there.
    func refresh(appears: Bool = false) async {
        guard connection != nil else { return }
        if let new = try? await ask(AssistantFeed.self, \.feed) { await take(new, appears: appears) } else if appears { await LiveCards.shared.update(appears: true) }
    }

    private func take(_ new: AssistantFeed, appears: Bool = false) async {
        let old = feed
        feed = new
        let looksNew = old?.cards != new.cards || old?.face != new.face || old?.style != new.style
        if looksNew || appears || old?.show != new.show { await LiveCards.shared.update(appears: appears) }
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
            let answer = try await ask(AssistantReply.self) { $0.press(button, card: id) }
            if let id { await put(answer.card, for: id) } else if let reply = answer.reply { await answered(reply, to: "") }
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
        do {
            guard let connection else { throw BoxError.notConnected }
            guard let request = connection.add(wish) else { throw BoxError.answer("This version of the app can't add that.") }
            let new = Made(isEvent: wish.type == "event", id: try JSONDecoder().decode(Created.self, from: await Box.send(request)).id, on: .now)
            made[Self.key(button, card)] = new
            await mark(button, card, done: true)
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
            try await Box.send(connection.remove(old.id, isEvent: old.isEvent))
            made[key] = nil
            await tellUndone(button, card)
        } catch {
            problem = "It couldn't be undone. \(self.text(error))"
        }
    }

    private func tellUndone(_ button: String, _ card: String?) async {
        await mark(button, card, done: false)
        _ = try? await ask(AssistantReply.self) { $0.press(button, card: card, undone: true) }
        if card != nil { AssistantKind.reload() }
    }

    private func mark(_ button: String, _ card: String?, done: Bool) async {
        if let card {
            guard var changed = feed?.cards.first(where: { $0.id == card }) else { return }
            changed.change(button) { $0.done = done }
            await put(changed, for: card)
        } else {
            if reply?.button?.id == button {
                reply?.button?.done = done
                await LiveCards.shared.update()
            }
            for message in talk.indices {
                for index in talk[message].answer.buttons.indices where talk[message].answer.buttons[index].id == button { talk[message].answer.buttons[index].done = done }
                for index in talk[message].answer.rows.indices where talk[message].answer.rows[index].add?.id == button { talk[message].answer.rows[index].add?.done = done }
            }
        }
    }

    // MARK: His screens

    func say(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        problem = nil
        talk.append(AssistantMessage(mine: text, at: .now))
        thinking = true
        asked = (text, .now)
        // So that the answer still reaches the live card when the iPhone is locked meanwhile.
        var waiting = UIBackgroundTaskIdentifier.invalid
        waiting = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(waiting) }
        await LiveCards.shared.update(appears: true)
        do {
            let answer = try await ask(AssistantReply.self) { $0.say(text) }
            if let cards = answer.cards, var new = feed {
                new.cards = cards
                new.show = answer.show ?? new.show
                feed = new
                AssistantKind.reload()
            }
            thinking = false
            asked = nil
            if let reply = answer.reply { await answered(reply, to: text) } else { await LiveCards.shared.update() }
        } catch {
            problem = self.text(error)
            thinking = false
            asked = nil
            await LiveCards.shared.update()
        }
        try? await Task.sleep(for: .seconds(2))
        await LiveCards.shared.update(again: true)
        UIApplication.shared.endBackgroundTask(waiting)
    }

    private func answered(_ message: AssistantMessage, to question: String) async {
        var message = message
        message.at = message.at ?? .now
        talk.append(message)
        show(message, question)
        await LiveCards.shared.update()
    }

    private func show(_ message: AssistantMessage, _ question: String) {
        let short = message.answer.short ?? ""
        reply = LiveCard.Reply(asked: question, text: short.isEmpty ? message.answer.text : short, at: message.at ?? .now, button: message.answer.buttons.first)
    }

    func startOver() async {
        guard let connection, !thinking else { return }
        do {
            try await Box.send(connection.forgetTalk)
            talk = []
            reply = nil
            await LiveCards.shared.update()
        } catch {
            problem = "The conversation is still there. \(self.text(error))"
        }
    }

    private struct Talk: Decodable { var talk: [AssistantMessage] }
    private struct Sent: Decodable { var sent: [AssistantCard] }

    func loadTalk() async {
        guard !thinking, !isDemo else { return }
        await load {
            let new = try await self.ask(Talk.self, \.talk).talk
            guard !self.thinking else { return }
            self.talk = new
            // An answer that came while the app was closed.
            if let last = new.last, !last.mine, let at = last.at, at > (self.reply?.at ?? .distantPast).addingTimeInterval(60) {
                self.show(last, new.dropLast().last { $0.mine }?.answer.text ?? "")
                await LiveCards.shared.update()
            }
        }
    }
    func loadSent() async { await load { self.sent = try await self.ask(Sent.self, \.sent).sent } }
    func loadAbout() async { await load { self.about = try await self.ask(AssistantAbout.self, \.about) } }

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
                try await Box.send(connection.change(changes))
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
        case let error as BoxError: error.localizedDescription
        case is DecodingError: "He gave an answer this version of the app can't read."
        default: "He isn't answering. \(error.localizedDescription)"
        }
    }
}
