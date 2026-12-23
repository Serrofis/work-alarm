import ActivityKit
import SwiftUI

@MainActor
final class Shopping: ObservableObject {
    static let shared = Shopping()

    @Published private(set) var list: ShoppingList {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "shoppingList") }
    }
    @Published private(set) var isPinned = false

    private init() {
        list = UserDefaults.standard.data(forKey: "shoppingList").flatMap { try? JSONDecoder().decode(ShoppingList.self, from: $0) } ?? ShoppingList()
        UserDefaults.standard.removeObject(forKey: "shopping")   // The copy of the groceries web app's list, up to 2.4.
        isPinned = isShowing
    }

    func change(_ edit: (inout ShoppingList) -> Void) {
        edit(&list)
        Task { await updateCard() }
    }

    func tick(_ title: String) async {
        list.tick(title)
        await updateCard(ticked: title)
    }

    // MARK: The card on the Lock Screen

    private var cards: [Activity<ShoppingCardAttributes>] { Activity<ShoppingCardAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale } }
    var isShowing: Bool { !cards.isEmpty }

    private func state(after shown: [String], ticked: String?) -> ShoppingCardAttributes.ContentState {
        .init(items: list.rows(after: shown, ticked: ticked, limit: ShoppingCardAttributes.rows).map { .init(id: $0.id, title: $0.title, done: $0.done) }, left: list.left)
    }

    func showCard() async throws {
        await hideCard()
        let state = state(after: [], ticked: nil)
        guard state.left > 0 else { return }
        await LiveCards.makeRoom()
        _ = try Activity.request(attributes: ShoppingCardAttributes(), content: .init(state: state, staleDate: nil, relevanceScore: 200))
        isPinned = true
    }

    func hideCard() async {
        for card in cards { await card.end(nil, dismissalPolicy: .immediate) }
        isPinned = false
    }

    /// The card stays when all is ticked, so that the last tick can be taken back. It goes with the next update.
    func updateCard(ticked: String? = nil) async {
        for card in cards {
            let shown = card.content.state.items
            let state = state(after: shown.map(\.id), ticked: ticked ?? shown.last(where: \.done)?.id)
            if state.left == 0 && ticked == nil {
                await card.end(nil, dismissalPolicy: .immediate)
            } else if state != card.content.state {
                await card.update(.init(state: state, staleDate: nil, relevanceScore: 200))
            }
        }
        isPinned = isShowing
    }
}

struct ShoppingView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var shopping = Shopping.shared
    @State private var typed = ""
    @FocusState private var typing: Bool

    var body: some View {
        Page(title: "Shopping") {
            if shopping.list.left > 0 || shopping.isPinned {
                Button(shopping.isPinned ? "Take off the Lock Screen" : "Show on the Lock Screen", systemImage: shopping.isPinned ? "pin.fill" : "pin") {
                    Task {
                        if shopping.isPinned { await shopping.hideCard() } else { do { try await shopping.showCard() } catch { Store.shared.show(error) } }
                    }
                }
                .labelStyle(.iconOnly).foregroundStyle(palette.accent).frame(width: 44, height: 44)
            }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("To buy").font(.manrope(19, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if shopping.list.items.contains(where: \.done) {
                        Button("Remove ticked") { shopping.change { $0.clearTicked() } }.foregroundStyle(palette.accent)
                    } else if shopping.list.left > 0 {
                        Text("\(shopping.list.left) left").foregroundStyle(palette.muted)
                    }
                }
                .padding(.bottom, 10)
                ForEach(shopping.list.items) { item in
                    Button { Task { await shopping.tick(item.id) } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle").foregroundStyle(palette.accent)
                            Text(item.title).strikethrough(item.done).foregroundStyle(item.done ? palette.muted : palette.text)
                        }
                        .row()
                    }
                    .accessibilityLabel((item.done ? "Untick " : "Tick ") + item.title)
                }
                if shopping.list.items.isEmpty { Text("Tap things below to add them.").foregroundStyle(palette.muted).row() }

                TextField("Add something else", text: $typed)
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit {
                        shopping.change { $0.add(typed) }
                        typed = ""
                    }
                    .padding(.horizontal, 16).frame(minHeight: 46)
                    .background(palette.track, in: .capsule)
                    .padding(.top, 14)

                if !shopping.list.own.isEmpty { section(ShoppingCategory(name: "My own", items: shopping.list.own), own: true) }
                ForEach(ShoppingCategory.all) { section($0) }
            }
            .buttonStyle(.plain)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func section(_ category: ShoppingCategory, own: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(category.name).font(.manrope(19, .bold)).accessibilityAddTraits(.isHeader)
            Flow(spacing: 8) {
                ForEach(category.items, id: \.self) { title in
                    let wanted = shopping.list.items.contains { $0.title == title && !$0.done }
                    let chip = Button { shopping.change { $0.pick(title) } } label: {
                        Text(title).font(.manrope(15, .semibold)).foregroundStyle(wanted ? palette.background : palette.text)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(wanted ? palette.accent : palette.track, in: .capsule)
                    }
                    .accessibilityLabel((wanted ? "Take off " : "Add ") + title)
                    if own {
                        chip.contextMenu { Button("Remove", systemImage: "trash", role: .destructive) { shopping.change { $0.forget(title) } } }
                    } else {
                        chip
                    }
                }
            }
        }
        .padding(.top, 24)
    }
}

/// Puts views side by side, and on a new line when one is full.
private struct Flow: Layout {
    var spacing: CGFloat

    private func places(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        places(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, places(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}
