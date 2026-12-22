/// The colours to choose from. How they look is in Palette.
enum Theme: String, Codable, CaseIterable, Identifiable {
    case forest, champagne, sapphire, oxblood, aubergine, graphite, deepSea
    var id: Self { self }

    var name: String {
        switch self {
        case .forest: "Forest"
        case .champagne: "Black and champagne"
        case .sapphire: "Midnight sapphire"
        case .oxblood: "Oxblood"
        case .aubergine: "Aubergine"
        case .graphite: "Graphite and ice"
        case .deepSea: "Deep sea and copper"
        }
    }
}
