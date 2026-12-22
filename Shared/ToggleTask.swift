import AppIntents

/// Ticks a task off from a widget. As a LiveActivityIntent it runs inside the app,
/// so the widget never needs the key to the calendar.
struct ToggleTask: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick a task"
    static let isDiscoverable = false

    @Parameter(title: "Task") var taskID: String

    init() {}
    init(taskID: String) { self.taskID = taskID }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        await Store.shared.toggle(taskID: taskID)
        #endif
        return .result()
    }
}
