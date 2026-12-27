import AppIntents

/// A button of his on a card or widget. As a LiveActivityIntent it runs inside the app, which has the key and does the adding.
struct PressAssistant: LiveActivityIntent {
    static let title: LocalizedStringResource = "Press a button of the assistant"
    static let isDiscoverable = false

    @Parameter(title: "Card") var card: String
    @Parameter(title: "Button") var button: String
    @Parameter(title: "Undo") var undo: Bool

    init() {}
    init(card: String, button: AssistantButton, undo: Bool = false) {
        self.card = card
        self.button = button.id
        self.undo = undo
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        if undo { await Assistant.shared.undo(button, card: card) } else { await Assistant.shared.press(button, card: card) }
        #endif
        return .result()
    }
}

/// For Shortcuts, which can run it at fixed times. It may put the live card on the Lock Screen while the app is closed.
struct RefreshAssistant: LiveActivityIntent {
    static let title: LocalizedStringResource = "Refresh the assistant"
    static let description = IntentDescription("Asks the assistant for news, and puts it on the live card and the widgets.")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        await Assistant.shared.refresh(byHand: true)
        #endif
        return .result()
    }
}
