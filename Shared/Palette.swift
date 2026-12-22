import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// One set of colours. Views read it from the environment, so widgets side by side can differ.
struct Palette: Equatable {
    /// The top of the background, which runs down into `background`.
    var top, background, raised, track, line, text, muted, accent, accentDeep, event, heart: Color

    private init(_ top: UInt32, _ background: UInt32, raised: UInt32, track: UInt32, line: UInt32, text: UInt32, muted: UInt32,
                 accent: UInt32, _ accentDeep: UInt32, event: UInt32, heart: UInt32) {
        self.top = Color(hex: top)
        self.background = Color(hex: background)
        self.raised = Color(hex: raised)
        self.track = Color(hex: track)
        self.line = Color(hex: line)
        self.text = Color(hex: text)
        self.muted = Color(hex: muted)
        self.accent = Color(hex: accent)
        self.accentDeep = Color(hex: accentDeep)
        self.event = Color(hex: event)
        self.heart = Color(hex: heart)
    }

    var backdrop: LinearGradient {
        LinearGradient(stops: [.init(color: top, location: 0), .init(color: background, location: 0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    func color(_ event: CalendarEvent) -> Color { event.isShared ? heart : event.isRota ? accent : self.event }

    static let forest = Palette(0x0D211C, 0x0D211C, raised: 0x15302A, track: 0x1A352D, line: 0x1D372F, text: 0xEEF5E6, muted: 0x8FAC9D, accent: 0xD3EE6A, 0x69C582, event: 0xFFA48F, heart: 0xFF9DBF)
    static let champagne = Palette(0x17161A, 0x0A0A0C, raised: 0x1D1B20, track: 0x232126, line: 0x26241F, text: 0xF4EFE6, muted: 0xA19A8D, accent: 0xECD3A0, 0xB08A4E, event: 0x93AED0, heart: 0xE59AA6)
    static let sapphire = Palette(0x101D3A, 0x070D1C, raised: 0x13203F, track: 0x182544, line: 0x1B2947, text: 0xEAF1FF, muted: 0x8FA2C4, accent: 0xA9CCFF, 0x4B78E6, event: 0xF0BE8C, heart: 0xFF9DBB)
    static let oxblood = Palette(0x2C1017, 0x14070A, raised: 0x30141B, track: 0x381820, line: 0x3B1A21, text: 0xFBEEE9, muted: 0xBD9793, accent: 0xF5BD9F, 0xBF4256, event: 0xD8C79F, heart: 0xFF9AA8)
    static let aubergine = Palette(0x241636, 0x100917, raised: 0x271938, track: 0x2C1D40, line: 0x302043, text: 0xF4EDFB, muted: 0xA996BD, accent: 0xDCC0FF, 0x8C5FD8, event: 0xF3B09E, heart: 0xFF9FC4)
    static let graphite = Palette(0x20252A, 0x0F1215, raised: 0x242A2F, track: 0x2A3036, line: 0x2B3137, text: 0xF2F5F7, muted: 0x98A3AB, accent: 0xEDF3F7, 0x8798A5, event: 0x7FD3D8, heart: 0xFF9FAE)
    static let deepSea = Palette(0x0C2B30, 0x051315, raised: 0x0F2E33, track: 0x12343A, line: 0x15383D, text: 0xECF6F4, muted: 0x86A9A8, accent: 0xF7B88B, 0xC4683C, event: 0x86D0C0, heart: 0xFFA3A8)

    static let slate = Palette(0x3B4C68, 0x2B394F, raised: 0x425370, track: 0x425472, line: 0x4A5B78, text: 0xF3F7FF, muted: 0xBFCCE0, accent: 0xCFE1FF, 0x86ABF0, event: 0xFFD09A, heart: 0xFFB3CB)
    static let mocha = Palette(0x5B4539, 0x422F26, raised: 0x624C3D, track: 0x634C3E, line: 0x6A5345, text: 0xFFF6EC, muted: 0xDDC8B8, accent: 0xF8D7A9, 0xD8975C, event: 0xB9DCD0, heart: 0xFFB9BC)
    static let sage = Palette(0x46594D, 0x32423A, raised: 0x506458, track: 0x506558, line: 0x596E61, text: 0xF6FBF2, muted: 0xCEDDD3, accent: 0xE6F4B6, 0xA2CE7E, event: 0xFFC9A3, heart: 0xFFBFD0)
    static let plum = Palette(0x634A60, 0x473344, raised: 0x6B5168, track: 0x6C5268, line: 0x72596F, text: 0xFFF3FA, muted: 0xDEC8D9, accent: 0xFBCFE4, 0xE397C2, event: 0xF7DDA0, heart: 0xFFB4B4)
    static let terracotta = Palette(0x7A4636, 0x5A3022, raised: 0x824D3B, track: 0x824E3C, line: 0x895443, text: 0xFFF4EC, muted: 0xEBCDBF, accent: 0xFFDDB3, 0xF79A68, event: 0xBFE3DD, heart: 0xFFC6CF)
    static let lagoon = Palette(0x1F5A62, 0x144048, raised: 0x26626A, track: 0x26636C, line: 0x2E6B74, text: 0xEFFCFA, muted: 0xB4D6D6, accent: 0xB9F5E6, 0x55C9B5, event: 0xFFD2A1, heart: 0xFFBBCB)
}

extension Theme {
    var palette: Palette {
        switch self {
        case .forest: .forest
        case .champagne: .champagne
        case .sapphire: .sapphire
        case .oxblood: .oxblood
        case .aubergine: .aubergine
        case .graphite: .graphite
        case .deepSea: .deepSea
        case .slate: .slate
        case .mocha: .mocha
        case .sage: .sage
        case .plum: .plum
        case .terracotta: .terracotta
        case .lagoon: .lagoon
        }
    }
}

extension EnvironmentValues {
    @Entry var palette = Palette.forest
}

extension Font {
    static func manrope(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        let name = switch weight {
        case .bold: "Manrope-Bold"
        case .semibold: "Manrope-SemiBold"
        case .regular: "Manrope-Regular"
        default: "Manrope-Medium"
        }
        return .custom(name, size: size, relativeTo: .body)
    }
}

extension CalendarEvent {
    var displayTitle: String { title.isEmpty ? "Untitled" : title }
}

extension Date {
    /// Always 24-hour, like the rota.
    var clock: String { formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: .current, calendar: .current)) }
}

/// "20h 53m", "2d 4h" or "8m".
func span(_ seconds: TimeInterval) -> String {
    let minutes = max(0, Int((seconds / 60).rounded(.up)))
    if minutes >= 2880 { return "\(minutes / 1440)d \(minutes % 1440 / 60)h" }
    if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m" }
    return "\(minutes)m"
}
