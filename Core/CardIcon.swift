/// The icons of the live cards, as letters of the font that tools/card_icons.py draws.
enum CardIcon: String {
    case work = "w", event = "e", heart = "h", moon = "m", washer = "l", flame = "f", stopwatch = "s", tasks = "t", cart = "c"

    static func timer(_ name: String) -> CardIcon {
        let name = name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        if has("laundry", "wash", "dryer") { return .washer }
        if has("oven", "cook", "food", "pasta", "rice", "bake", "egg", "stove") { return .flame }
        if has("nap", "sleep", "rest") { return .moon }
        return .stopwatch
    }
}
