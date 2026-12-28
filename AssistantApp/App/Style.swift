import SwiftUI

/// The colours of the screens, which follow the style of his cards.
struct Palette {
    var background, raised, track, text, accent, event: Color
    var line: Color { .white.opacity(0.12) }
    var muted: Color { text.opacity(0.62) }

    init(_ style: AssistantStyle) {
        background = Color(hex: style == .red ? 0x120506 : 0x000000)
        raised = Color(hex: style == .red ? 0x2C0C10 : 0x1B1917)
        track = Color(hex: style == .red ? 0x3A1318 : 0x2A2724)
        text = style.look.text
        accent = Color(hex: 0xFF8F86)
        event = Color(hex: 0xFFC27A)
    }
}

extension EnvironmentValues {
    @Entry var palette = Palette(.black)
}

extension View {
    func notice(_ color: Color) -> some View { modifier(Notice(color: color)) }
    /// A row on a hairline, tall enough to tap.
    func row() -> some View { modifier(Row()) }
}

private struct Notice: ViewModifier {
    @Environment(\.palette) private var palette
    var color: Color

    func body(content: Content) -> some View {
        content.font(.manrope(15))
            .foregroundStyle(color)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(palette.raised, in: .rect(cornerRadius: 14))
            .padding(.bottom, 14)
    }
}

private struct Row: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .contentShape(.rect)
            .overlay(alignment: .top) { palette.line.frame(height: 1) }
    }
}

/// Views side by side, on as many lines as they need.
struct Flow: Layout {
    var spacing: CGFloat

    private func places(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        places(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, places(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}
