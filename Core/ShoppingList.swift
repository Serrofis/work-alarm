/// The shopping list, kept on the iPhone only. A title is on it once.
struct ShoppingList: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var title: String
        var done = false
        var id: String { title }
    }
    var items: [Item] = []
    /// Things typed in, kept to pick again.
    var own: [String] = []

    var left: Int { items.filter { !$0.done }.count }

    /// A tap in the categories: puts it on the list, takes it off again, or asks for it anew when it was ticked.
    mutating func pick(_ title: String) {
        guard let index = items.firstIndex(where: { $0.title == title }) else { return items.append(Item(title: title)) }
        if items[index].done { items[index].done = false } else { items.remove(at: index) }
    }

    mutating func tick(_ title: String) {
        if let index = items.firstIndex(where: { $0.title == title }) { items[index].done.toggle() }
    }

    /// Something typed in. If the categories already have it, that one is used.
    mutating func add(_ text: String) {
        var title = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = title.first else { return }
        title = first.uppercased() + title.dropFirst()
        let known = ShoppingCategory.all.flatMap(\.items) + own
        if let same = known.first(where: { $0.lowercased() == title.lowercased() }) { title = same } else { own.append(title) }
        if let index = items.firstIndex(where: { $0.title == title }) { items[index].done = false } else { items.append(Item(title: title)) }
    }

    mutating func forget(_ title: String) {
        own.removeAll { $0 == title }
        items.removeAll { $0.title == title }
    }

    mutating func clearTicked() { items.removeAll(where: \.done) }

    /// The rows for a card with little room. What is on it stays put, so that the item just ticked can
    /// be unticked again; those ticked before it make room for the next ones.
    func rows(after shown: [String], ticked: String?, limit: Int) -> [Item] {
        var rows = shown.compactMap { id in items.first { $0.id == id && (!$0.done || id == ticked) } }
        for item in items where !item.done && rows.count < limit && !rows.contains(where: { $0.id == item.id }) { rows.append(item) }
        return Array(rows.prefix(limit))
    }
}

struct ShoppingCategory: Identifiable {
    var name: String
    var items: [String]
    var id: String { name }

    static let all = [
        ShoppingCategory(name: "Vegetables", items: ["Tomatoes", "Cucumbers", "Potatoes", "Onions", "Garlic", "Peppers", "Lettuce", "Carrots", "Courgettes", "Aubergines", "Broccoli", "Mushrooms", "Spinach", "Herbs"]),
        ShoppingCategory(name: "Fruit", items: ["Apples", "Bananas", "Oranges", "Lemons", "Pears", "Grapes", "Strawberries", "Kiwis", "Avocados"]),
        ShoppingCategory(name: "Bread", items: ["Bread", "Sliced bread", "Pita bread", "Rusks", "Wraps", "Croissants"]),
        ShoppingCategory(name: "Dairy and eggs", items: ["Milk", "Eggs", "Yoghurt", "Feta", "Sliced cheese", "Grated cheese", "Butter", "Cream"]),
        ShoppingCategory(name: "Meat and fish", items: ["Chicken", "Minced meat", "Pork", "Beef", "Sausages", "Bacon", "Ham", "Turkey", "Fish", "Prawns"]),
        ShoppingCategory(name: "Cupboard", items: ["Pasta", "Rice", "Flour", "Sugar", "Salt", "Pepper", "Olive oil", "Vinegar", "Tomato sauce", "Lentils", "Beans", "Chickpeas", "Tuna", "Cereal", "Oats", "Honey", "Jam", "Mustard", "Mayonnaise", "Ketchup"]),
        ShoppingCategory(name: "Frozen", items: ["Frozen vegetables", "Frozen fries", "Pizza", "Pies", "Ice cream"]),
        ShoppingCategory(name: "Drinks", items: ["Water", "Sparkling water", "Coffee", "Tea", "Juice", "Soft drinks", "Beer", "Wine"]),
        ShoppingCategory(name: "Snacks", items: ["Chocolate", "Biscuits", "Crisps", "Nuts", "Crackers", "Protein bars"]),
        ShoppingCategory(name: "Household", items: ["Toilet paper", "Kitchen roll", "Bin bags", "Washing-up liquid", "Laundry detergent", "Fabric softener", "Bleach", "Sponges", "Foil", "Baking paper", "Batteries", "Light bulbs"]),
        ShoppingCategory(name: "Bathroom", items: ["Shampoo", "Shower gel", "Soap", "Toothpaste", "Toothbrushes", "Deodorant", "Razors", "Tissues", "Cotton buds", "Plasters", "Sunscreen"]),
    ]
}
