/// The colours to choose from. How they look is in Palette.
enum Theme: String, Codable, CaseIterable, Identifiable {
    case forest, champagne, sapphire, oxblood, aubergine, graphite, deepSea
    case slate, mocha, sage, plum, terracotta, lagoon
    var id: Self { self }

    /// The darkest ones, listed first.
    static let dark: [Theme] = [.forest, .champagne, .sapphire, .oxblood, .aubergine, .graphite, .deepSea]
    static let softer = allCases.filter { !dark.contains($0) }

    var name: String {
        switch self {
        case .forest: "Forest"
        case .champagne: "Black and champagne"
        case .sapphire: "Midnight sapphire"
        case .oxblood: "Oxblood"
        case .aubergine: "Aubergine"
        case .graphite: "Graphite and ice"
        case .deepSea: "Deep sea and copper"
        case .slate: "Slate blue"
        case .mocha: "Mocha"
        case .sage: "Sage"
        case .plum: "Dusty plum"
        case .terracotta: "Terracotta"
        case .lagoon: "Lagoon"
        }
    }
}
