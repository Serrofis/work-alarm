import SwiftUI

/// The colours of one live card. Each kind of card has its own, so that you know it at a glance.
struct CardColors {
    var top, bottom, accent: Color
    let text = Color.white
    let muted = Color.white.opacity(0.68)
    let track = Color.white.opacity(0.16)

    private init(_ top: UInt32, _ bottom: UInt32, _ accent: UInt32) {
        self.top = Color(hex: top)
        self.bottom = Color(hex: bottom)
        self.accent = Color(hex: accent)
    }

    var gradient: LinearGradient { LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing) }

    static let work = CardColors(0x46260F, 0x1F1009, 0xFFB067)
    static let event = CardColors(0x37194D, 0x190B26, 0xDBA4FF)
    static let shared = CardColors(0x4F1530, 0x250917, 0xFF9DBF)
    static let sleep = CardColors(0x1B2560, 0x0B0F2C, 0xA9BCFF)
    static let timer = CardColors(0x0C3F49, 0x051D23, 0x74E3EF)
    static let tasks = CardColors(0x453708, 0x1F1903, 0xFFDC62)
    static let shopping = CardColors(0x143F22, 0x081E10, 0x8FE9A0)
}

struct CardIconView: View {
    var icon: CardIcon
    var size: CGFloat

    var body: some View {
        Text(icon.rawValue).font(.custom("CardIcons", fixedSize: size)).fixedSize().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// The big time left.
struct CardCountdown: View {
    var range: ClosedRange<Date>
    var color: Color
    var size: CGFloat = 34
    var trailing = false

    var body: some View {
        Text(timerInterval: range, countsDown: true)
            .font(.manrope(size, .bold)).monospacedDigit().foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.7)
            .multilineTextAlignment(trailing ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: trailing ? .trailing : .leading)
    }
}

struct CardBar: View {
    var range: ClosedRange<Date>
    var color: Color

    var body: some View {
        ProgressView(timerInterval: range, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            .progressViewStyle(.linear).tint(color)
    }
}

/// The circle in front of something to tick.
struct CardTick: View {
    var done: Bool
    var color: Color

    var body: some View {
        Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(color).fontWeight(.semibold)
    }
}

extension View {
    /// iOS cuts cards off at 160 points, so larger text settings can't be followed.
    func card(_ colors: CardColors, vertical: CGFloat = 14) -> some View {
        foregroundStyle(colors.text)
            .dynamicTypeSize(.large)
            .padding(.horizontal, 16).padding(.vertical, vertical)
            .background(colors.gradient)
    }
}
