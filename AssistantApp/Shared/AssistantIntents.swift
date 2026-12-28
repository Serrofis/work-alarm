import AppIntents

/// A button of his on a card or widget. As a LiveActivityIntent it runs inside the app, which has the key and does the adding.
struct PressAssistant: LiveActivityIntent {
    static let title: LocalizedStringResource = "Press a button of the assistant"
    static let isDiscoverable = false

    /// Empty for a button under an answer in the talk.
    @Parameter(title: "Card") var card: String
    @Parameter(title: "Button") var button: String
    @Parameter(title: "Undo") var undo: Bool

    init() {}
    init(card: String?, button: AssistantButton) {
        self.card = card ?? ""
        self.button = button.id
        undo = button.isDone
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        let card = card.isEmpty ? nil : card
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
        await Assistant.shared.refresh(appears: true)
        #endif
        return .result()
    }
}

/// Runs inside the app, which has to be opened to listen.
struct TalkToAssistant: AppIntent {
    static let title: LocalizedStringResource = "Talk to the assistant"
    static let description = IntentDescription("Opens the assistant, listening.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        Router.shared.listens = true
        #endif
        return .result()
    }
}
