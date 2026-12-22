import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    static let forest = Color(hex: 0x0D211C)
    static let raised = Color(hex: 0x15302A)
    static let track = Color(hex: 0x1A352D)
    static let hairline = Color(hex: 0x1D372F)
    static let cream = Color(hex: 0xEEF5E6)
    static let sage = Color(hex: 0x8FAC9D)
    static let lime = Color(hex: 0xD3EE6A)
    static let leaf = Color(hex: 0x69C582)
    static let peach = Color(hex: 0xFFA48F)
    static let rose = Color(hex: 0xFF9DBF)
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
    var color: Color { isShared ? .rose : isRota ? .lime : .peach }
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
