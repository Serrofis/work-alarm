import AppIntents
import SwiftUI
import WidgetKit

struct TasksCardView: View {
    var list: BoardList

    var body: some View {
        let colors = CardColors.tasks
        HStack(spacing: 16) {
            VStack(spacing: 5) {
                CardIconView(icon: .tasks, size: 50).foregroundStyle(colors.accent)
                Text(list.status).font(.manrope(14, .bold)).fixedSize()
            }
            VStack(spacing: 0) {
                ForEach(list.items.prefix(3)) { item in
                    if item.id != list.items.first?.id { colors.track.frame(height: 1) }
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
    var list: BoardList

    var body: some View {
        let colors = CardColors.shopping
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                CardIconView(icon: .cart, size: 28).foregroundStyle(colors.accent)
                Text("Shopping").font(.manrope(17, .bold))
                Spacer()
                Text(list.status).font(.manrope(14, .bold)).foregroundStyle(colors.accent)
            }
            LazyVGrid(columns: [GridItem(spacing: 6), GridItem()], spacing: 5) {
                ForEach(list.items) { item in
                    ListChip(item: item, colors: colors, height: 30) { TickShopping(id: $0) }
                }
            }
        }
        .card(colors, vertical: 11)
    }
}

/// A list that shares the card: how many are left, and the first few to tick.
struct ListBlock<Tick: AppIntent>: View {
    var list: BoardList
    var icon: CardIcon
    var colors: CardColors
    var height: CGFloat
    var tick: (String) -> Tick

    var body: some View {
        let tall = height > 60, low = height < 45
        HStack(spacing: 10) {
            if tall {
                VStack(spacing: 1) {
                    CardIconView(icon: icon, size: 32).foregroundStyle(colors.accent)
                    Text(list.status).font(.manrope(12, .bold))
                }
                .fixedSize()
            } else {
                CardIconView(icon: icon, size: low ? 24 : 28).foregroundStyle(colors.accent)
                Text("\(list.left)").font(.manrope(16, .bold)).foregroundStyle(colors.accent).accessibilityLabel(list.status)
            }
            // Rows by hand, because a lazy grid only takes the width of its words here.
            VStack(spacing: 4) {
                ForEach(0..<(tall ? 2 : 1), id: \.self) { row in
                    let items = list.items.dropFirst(row * 2).prefix(2)
                    if !items.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(items) { ListChip(item: $0, colors: colors, height: low ? 27 : height > 70 ? 30 : 26, tick: tick).frame(maxWidth: .infinity) }
                            if items.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ListChip<Tick: AppIntent>: View {
    var item: BoardList.Item
    var colors: CardColors
    var height: CGFloat
    var tick: (String) -> Tick

    var body: some View {
        Button(intent: tick(item.id)) {
            HStack(spacing: 7) {
                CardTick(done: item.done, color: colors.accent)
                Text(item.title).strikethrough(item.done).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .font(.manrope(height < 30 ? 14 : 15, .semibold))
            .padding(.horizontal, 9)
            .frame(height: height)
            .background(colors.track, in: .capsule)
            .opacity(item.done ? 0.6 : 1)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel((item.done ? "Untick " : "Tick ") + item.title)
    }
}

extension BoardList {
    var status: String { left == 0 ? "All done" : "\(left) \(dueOnly ? "due" : "left")" }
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
        await Boards.shared.pinShopping(true)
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
        await Boards.shared.pinTasks(true)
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
