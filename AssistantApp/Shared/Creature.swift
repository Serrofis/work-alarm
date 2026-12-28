import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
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

extension Date {
    /// Always 24-hour.
    var clock: String { formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: .current, calendar: .current)) }
}

/// Him: 14 by 10 squares, drawn without smoothing. In one colour, his eyes are holes.
struct Creature: View {
    var face = AssistantFace.watch
    /// How many points a square is.
    var square: CGFloat
    var oneColour = false

    private typealias Patch = (x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat)

    var body: some View {
        Canvas { context, _ in
            func fill(_ patches: [Patch], _ color: UInt32) {
                context.fill(path(patches), with: .color(Color(hex: color)))
            }
            let raised: CGFloat = face == .report ? 2 : 0
            if oneColour {
                context.fill(outline(raised), with: .foreground)
            } else {
                fill([(3, 8, 1, 2), (5, 8, 1, 2), (8, 8, 1, 2), (10, 8, 1, 2)], 0xB3222C)
                fill([(3, 0, 2, 1), (9, 0, 2, 1), (2, 1, 10, 7), (0, 4, 2, 2), (12, 4 - raised, 2, 2)], 0xE8393D)
                fill([(2, 1, 10, 1)], 0xFF5A53)
                fill([(2, 7, 10, 1), (0, 5, 2, 1), (12, 5 - raised, 2, 1)], 0xB3222C)
                fill(brows, 0x7A141B)
                fill(eyes, 0x0B0B0D)
            }
        }
        .frame(width: 14 * square, height: 10 * square)
        .accessibilityHidden(true)
    }

    private var brows: [Patch] {
        switch face {
        case .watch, .report: [(3, 2, 3, 1), (8, 2, 3, 1)]
        case .read: [(3, 4, 3, 1), (8, 4, 3, 1)]
        case .sleep: []
        }
    }
    private var eyes: [Patch] {
        switch face {
        case .watch, .report: [(4, 3, 1, 2), (9, 3, 1, 2)]
        case .read: [(4, 5, 1, 1), (9, 5, 1, 1)]
        case .sleep: [(3, 5, 3, 1), (8, 5, 3, 1)]
        }
    }

    private func path(_ patches: [Patch]) -> Path {
        Path { path in
            for patch in patches { path.addRect(CGRect(x: patch.x * square, y: patch.y * square, width: patch.width * square, height: patch.height * square)) }
        }
    }

    /// One line all around, because squares side by side would show their seams. The eyes run the other way, which cuts them out.
    private func outline(_ raised: CGFloat) -> Path {
        var corners: [(CGFloat, CGFloat)] = [(3, 0), (5, 0), (5, 1), (9, 1), (9, 0), (11, 0), (11, 1), (12, 1)]
        corners += [(12, 4 - raised), (14, 4 - raised), (14, 6 - raised), (12, 6 - raised)]
        corners += [(12, 8), (11, 8), (11, 10), (10, 10), (10, 8), (9, 8), (9, 10), (8, 10), (8, 8), (6, 8), (6, 10), (5, 10), (5, 8), (4, 8), (4, 10), (3, 10), (3, 8)]
        corners += [(2, 8), (2, 6), (0, 6), (0, 4), (2, 4), (2, 1), (3, 1)]
        return Path { path in
            func add(_ corners: [(CGFloat, CGFloat)]) {
                path.addLines(corners.map { CGPoint(x: $0.0 * square, y: $0.1 * square) })
                path.closeSubpath()
            }
            add(corners)
            for eye in eyes { add([(eye.x, eye.y), (eye.x, eye.y + eye.height), (eye.x + eye.width, eye.y + eye.height), (eye.x + eye.width, eye.y)]) }
        }
    }
}

/// The colours of his cards and widgets.
struct AssistantLook {
    var top, bottom, headline, text, main, mainText, other: Color
    var start: UnitPoint, end: UnitPoint

    static let black = AssistantLook(top: Color(hex: 0x211E1C), bottom: Color(hex: 0x0B0A0A), headline: Color(hex: 0xF3E9DC), text: Color(hex: 0xF3E9DC),
                                     main: Color(hex: 0xF3E9DC), mainText: Color(hex: 0x14100E), other: .white.opacity(0.11),
                                     start: UnitPoint(x: 0.33, y: 0.03), end: UnitPoint(x: 0.67, y: 0.97))   // 160 degrees
    static let red = AssistantLook(top: Color(hex: 0x54151A), bottom: Color(hex: 0x1D0709), headline: Color(hex: 0xFFB3AD), text: .white,
                                   main: Color(hex: 0xFF8F86), mainText: Color(hex: 0x2A0709), other: .white.opacity(0.12),
                                   start: UnitPoint(x: 0.25, y: 0.07), end: UnitPoint(x: 0.75, y: 0.93))   // 150 degrees

    var gradient: LinearGradient { LinearGradient(colors: [top, bottom], startPoint: start, endPoint: end) }
    var muted: Color { text.opacity(0.62) }
    var line: Color { .white.opacity(0.12) }
}

extension AssistantStyle {
    var look: AssistantLook { self == .red ? .red : .black }
    var name: String { self == .red ? "Deep red" : "Black" }
}

/// A button with words, wide as they are.
struct AssistantPill: View {
    var label: String
    var look: AssistantLook
    var main = false
    var height: CGFloat = 34
    var size: CGFloat = 14
    var icon: String?

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(size: size * 0.9, weight: .semibold)) }
            Text(label)
        }
        .font(.manrope(size, .bold)).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(main ? look.mainText : look.text)
            .padding(.horizontal, height * 0.46)
            .frame(height: height)
            .background(main ? look.main : look.other, in: .capsule)
            .contentShape(.capsule)
    }
}

extension AssistantButton {
    var symbol: String {
        switch kind {
        case "lookup": "magnifyingglass"
        case "task": "checklist"
        case "event": "calendar.badge.plus"
        case "dismiss": "xmark"
        default: "lightbulb"
        }
    }
}

enum AssistantLink {
    static let talk = URL(string: "boxassistant://talk")!
    /// Opens with the microphone on.
    static let dictate = URL(string: "boxassistant://talk/listen")!
}
