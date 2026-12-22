import ActivityKit
import SwiftUI

@MainActor
final class Shopping: ObservableObject {
    static let shared = Shopping()

    /// Nil until the box has given the list once.
    @Published private(set) var list: ShoppingList? {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "shopping") }
    }
    @Published private(set) var problem: String?

    private init() { list = UserDefaults.standard.data(forKey: "shopping").flatMap { try? JSONDecoder().decode(ShoppingList.self, from: $0) } }

    /// Without an answer the last copy stays.
    func load() async {
        guard let connection = Store.shared.connection, connection.opensCalendar,
              let data = try? await Hub.send(connection.groceries), let new = try? JSONDecoder().decode(ShoppingList.self, from: data) else { return }
        if new != list { list = new }
        await updateCard()
    }

    func tick(_ id: String) async {
        if list?.items.contains(where: { $0.id == id }) != true { await load() }
        guard let connection = Store.shared.connection, let index = list?.items.firstIndex(where: { $0.id == id }) else { return }
        let done = !list!.items[index].done
        list!.items[index].done = done   // Shown at once, and put right below if the box refuses.
        await updateCard(ticked: id)
        do {
            try await Hub.send(connection.tickGrocery(id, done: done))
            problem = nil
        } catch {
            problem = error.localizedDescription
            if let index = list?.items.firstIndex(where: { $0.id == id }) { list!.items[index].done = !done }
            await updateCard(ticked: id)
        }
    }

    // MARK: The card on the Lock Screen

    private var cards: [Activity<ShoppingCardAttributes>] { Activity<ShoppingCardAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale } }
    var isShowing: Bool { !cards.isEmpty }

    private func state(after shown: [String], ticked: String?) -> ShoppingCardAttributes.ContentState {
        let list = list ?? ShoppingList(items: [])
        return .init(items: list.rows(after: shown, ticked: ticked, limit: ListCardAttributes.rows).map { .init(id: $0.id, title: $0.title, done: $0.done) },
                     left: list.left, theme: Store.shared.settings.theme)
    }

    func showCard() async throws {
        await hideCard()
        await load()
        let state = state(after: [], ticked: nil)
        guard state.left > 0 else { return }
        await LiveCards.makeRoom()
        _ = try Activity.request(attributes: ShoppingCardAttributes(shop: list?.shop), content: .init(state: state, staleDate: nil, relevanceScore: 200))
    }

    func hideCard() async {
        for card in cards { await card.end(nil, dismissalPolicy: .immediate) }
    }

    /// The card stays when all is ticked, so that the last tick can be taken back. It goes with the next reading.
    private func updateCard(ticked: String? = nil) async {
        for card in cards {
            let shown = card.content.state.items
            let state = state(after: shown.map(\.id), ticked: ticked ?? shown.last(where: \.done)?.id)
            if state.left == 0 && ticked == nil {
                await card.end(nil, dismissalPolicy: .immediate)
            } else if state != card.content.state {
                await card.update(.init(state: state, staleDate: nil, relevanceScore: 200))
            }
        }
    }
}

/// The row under the tasks, which opens the list.
struct ShoppingRow: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var shopping = Shopping.shared
    @State private var open = false
    @State private var pinned = false

    var body: some View {
        if let list = shopping.list {
            HStack {
                Button { open = true } label: {
                    HStack {
                        Text("Shopping").font(.manrope(19, .bold))
                        Spacer()
                        Text(list.left == 0 ? "All done" : "\(list.left) to get").foregroundStyle(palette.muted)
                    }
                    .contentShape(.rect)
                }
                if list.left > 0 || pinned {
                    Button(pinned ? "Take off the Lock Screen" : "Show on the Lock Screen", systemImage: pinned ? "pin.fill" : "pin") {
                        Task {
                            if pinned { await shopping.hideCard() } else { do { try await shopping.showCard() } catch { Store.shared.show(error) } }
                            pinned = shopping.isShowing
                        }
                    }
                    .labelStyle(.iconOnly).foregroundStyle(palette.accent).frame(width: 40, height: 40)
                }
            }
            .onAppear { pinned = shopping.isShowing }
            .sheet(isPresented: $open) { ShoppingView().preferredColorScheme(.dark).tint(palette.accent).environment(\.palette, palette) }
        }
    }
}

struct ShoppingView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var shopping = Shopping.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(shopping.list?.items ?? []) { item in
                        Button { Task { await shopping.tick(item.id) } } label: {
                            Label {
                                Text(item.title).strikethrough(item.done).foregroundStyle(item.done ? palette.muted : palette.text)
                            } icon: {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            }
                        }
                    }
                    if shopping.list?.items.isEmpty ?? true { Text("The list is empty").foregroundStyle(palette.muted) }
                } footer: {
                    if let problem = shopping.problem { Text(problem) } else if let shop = shopping.list?.shop { Text("Cheapest at \(shop). Add and remove things in the groceries app.") }
                }
            }
            .refreshable { await shopping.load() }
            .navigationTitle("Shopping")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
