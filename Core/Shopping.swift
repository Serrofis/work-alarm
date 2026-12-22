import Foundation

/// The shared shopping list, from the groceries web app.
struct ShoppingList: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var done: Bool
    }
    var items: [Item]
    /// The cheapest shop that has everything.
    var shop: String?

    var left: Int { items.filter { !$0.done }.count }

    /// The rows for a card with little room. What is on it stays put, so that the item just ticked can
    /// be unticked again; those ticked before it make room for the next ones.
    func rows(after shown: [String], ticked: String?, limit: Int) -> [Item] {
        var rows = shown.compactMap { id in items.first { $0.id == id && (!$0.done || id == ticked) } }
        for item in items where !item.done && rows.count < limit && !rows.contains(where: { $0.id == item.id }) { rows.append(item) }
        return Array(rows.prefix(limit))
    }
}
