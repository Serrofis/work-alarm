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

/// The shopping list. Its own type, so that it and the tasks can both be there.
struct ShoppingCardAttributes: ActivityAttributes {
    typealias ContentState = ListCardAttributes.ContentState

    static let rows = 6
}

struct ListCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ListCardAttributes.self) { context in
            TasksCardView(state: context.state, dueOnly: context.attributes.dueOnly)
        } dynamicIsland: { context in
            island(context.attributes.title, "checklist", context.state)
        }
    }
}

struct ShoppingCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShoppingCardAttributes.self) { context in
            ShoppingCardView(state: context.state)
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

struct TasksCardView: View {
    var state: ListCardAttributes.ContentState
    var dueOnly: Bool

    var body: some View {
        let colors = CardColors.tasks
        HStack(spacing: 16) {
            VStack(spacing: 5) {
                CardIconView(icon: .tasks, size: 50).foregroundStyle(colors.accent)
                Text(state.left == 0 ? "All done" : "\(state.left) \(dueOnly ? "due" : "left")").font(.manrope(14, .bold)).fixedSize()
            }
            VStack(spacing: 0) {
                ForEach(state.items) { item in
                    if item.id != state.items.first?.id { colors.track.frame(height: 1) }
                    Button(intent: ToggleTask(taskID: item.id)) {
                        HStack(spacing: 9) {
                            CardTick(done: item.done, color: colors.accent)
                            Text(item.title).strikethrough(item.done).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .opacity(item.done ? 0.6 : 1)
                        .frame(height: 34)
                        .contentShape(.rect)
                    }
                    .accessibilityLabel((item.done ? "Untick " : "Tick ") + item.title)
                }
            }
            .font(.manrope(16))
            .buttonStyle(.plain)
        }
        .card(colors, vertical: 12)
    }
}

struct ShoppingCardView: View {
    var state: ListCardAttributes.ContentState

    var body: some View {
        let colors = CardColors.shopping
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                CardIconView(icon: .cart, size: 28).foregroundStyle(colors.accent)
                Text("Shopping").font(.manrope(17, .bold))
                Spacer()
                Text(state.left == 0 ? "All done" : "\(state.left) left").font(.manrope(14, .bold)).foregroundStyle(colors.accent)
            }
            LazyVGrid(columns: [GridItem(spacing: 6), GridItem()], spacing: 5) {
                ForEach(state.items) { item in
                    Button(intent: TickShopping(id: item.id)) {
                        HStack(spacing: 7) {
                            CardTick(done: item.done, color: colors.accent)
                            Text(item.title).strikethrough(item.done).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 30)
                        .background(colors.track, in: .capsule)
                        .opacity(item.done ? 0.6 : 1)
                        .contentShape(.capsule)
                    }
                    .accessibilityLabel((item.done ? "Untick " : "Tick ") + item.title)
                }
            }
            .font(.manrope(15, .semibold))
            .buttonStyle(.plain)
        }
        .card(colors, vertical: 11)
    }
}

struct TickShopping: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick something to buy"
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
