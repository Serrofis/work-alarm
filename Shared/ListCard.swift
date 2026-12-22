import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// A list to tick off on the Lock Screen, started by hand.
struct ListCardAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Only the first few, because the card has no room for more.
        var items: [Item]
        var left: Int
        var theme: Theme?
    }
    struct Item: Codable, Hashable, Identifiable {
        var id: String
        var title: String
        var done = false
    }

    var title: String
    /// Only tasks that are due, or all of them.
    var dueOnly: Bool

    static let rows = 3
}

/// The shared shopping list. Its own type, so that it and the tasks can both be there.
struct ShoppingCardAttributes: ActivityAttributes {
    typealias ContentState = ListCardAttributes.ContentState
    var shop: String?
}

struct ListCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ListCardAttributes.self) { context in
            ListCardView(title: context.attributes.title, state: context.state) { ToggleTask(taskID: $0) }
        } dynamicIsland: { context in
            island(context.attributes.title, "checklist", context.state)
        }
    }
}

struct ShoppingCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShoppingCardAttributes.self) { context in
            ListCardView(title: context.attributes.shop ?? "Shopping", state: context.state) { TickGrocery(id: $0) }
        } dynamicIsland: { context in
            island("Shopping", "cart", context.state)
        }
    }
}

private func island(_ title: String, _ symbol: String, _ state: ListCardAttributes.ContentState) -> DynamicIsland {
    DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { Text(title) }
        DynamicIslandExpandedRegion(.trailing) { Text("\(state.left) left") }
    } compactLeading: {
        Image(systemName: symbol)
    } compactTrailing: {
        Text("\(state.left)")
    } minimal: {
        Text("\(state.left)")
    }
}

struct ListCardView<Tick: AppIntent>: View {
    var title: String
    var state: ListCardAttributes.ContentState
    var tick: (String) -> Tick

    var body: some View {
        let palette = (state.theme ?? .forest).palette
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.manrope(16, .bold)).lineLimit(1)
                Spacer()
                Text(state.left == 0 ? "All done" : "\(state.left) left").font(.manrope(14)).foregroundStyle(palette.muted)
            }
            ForEach(state.items) { item in
                Button(intent: tick(item.id)) {
                    HStack(spacing: 10) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle").foregroundStyle(palette.accent)
                        Text(item.title).strikethrough(item.done).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .opacity(item.done ? 0.6 : 1)
                    .frame(minHeight: 28)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel((item.done ? "Untick " : "Tick ") + item.title)
            }
        }
        .font(.manrope(16))
        .foregroundStyle(palette.text)
        .padding(.horizontal, 18).padding(.vertical, 13)
        .background(palette.backdrop)
        .activityBackgroundTint(palette.background)
        .activitySystemActionForegroundColor(palette.text)
    }
}

struct TickGrocery: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick a grocery"
    static let isDiscoverable = false

    @Parameter(title: "Item") var id: String

    init() {}
    init(id: String) { self.id = id }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        await Shopping.shared.tick(id)
        #endif
        return .result()
    }
}

struct ShowShopping: LiveActivityIntent {
    static let title: LocalizedStringResource = "Show the shopping list on the Lock Screen"
    static let description = IntentDescription("Puts the shopping list on the Lock Screen, to tick off there.")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        try await Shopping.shared.showCard()
        #endif
        return .result()
    }
}

struct ShoppingControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "showShopping") {
            ControlWidgetButton(action: ShowShopping()) { Label("Shopping list", systemImage: "cart") }
        }
        .displayName("Shopping list")
        .description("Puts the shopping list on the Lock Screen.")
    }
}

struct ShowTasks: LiveActivityIntent {
    static let title: LocalizedStringResource = "Show my tasks on the Lock Screen"
    static let description = IntentDescription("Puts today's tasks on the Lock Screen, to tick off there.")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        try await ListCards.showTasks(Store.shared.snapshot)
        #endif
        return .result()
    }
}

struct TasksControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "showTasks") {
            ControlWidgetButton(action: ShowTasks()) { Label("Show my tasks", systemImage: "pin") }
        }
        .displayName("Show my tasks")
        .description("Puts today's tasks on the Lock Screen.")
    }
}
