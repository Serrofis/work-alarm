import SwiftUI

/// The day as a 24-hour ring with midnight at the top: shift, other events and alarms.
struct DayDial: View {
    @Environment(\.palette) private var palette
    var day: Date
    var events: [CalendarEvent]
    var alarms: [Date]
    var now: Date?
    /// Hour numbers around the ring. Small widgets leave them out to make the ring bigger.
    var showsHours = true

    private let calendar = Calendar.current

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let line = size * 0.08
            let radius = size / 2 - line / 2 - (showsHours ? size * 0.09 : 0)
            ZStack {
                Circle().stroke(palette.track, lineWidth: line).frame(width: radius * 2)
                ForEach(events.filter { !$0.isAllDay }) { event in
                    if let arc = Day.arc(from: event.start, to: event.end, on: day, calendar) {
                        ring(arc, radius, line).foregroundStyle(event.isRota
                            ? AnyShapeStyle(LinearGradient(colors: [palette.accent, palette.accentDeep], startPoint: .topTrailing, endPoint: .bottomLeading))
                            : AnyShapeStyle(palette.color(event)))
                    }
                }
                Canvas { context, canvas in
                    let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                    func point(_ fraction: Double, _ distance: CGFloat) -> CGPoint {
                        let angle = CGFloat(fraction * 2 * .pi), across: CGFloat = sin(angle), up: CGFloat = cos(angle)
                        return CGPoint(x: center.x + distance * across, y: center.y - distance * up)
                    }
                    func tick(_ fraction: Double, _ from: CGFloat, _ to: CGFloat, _ color: Color, _ width: CGFloat) {
                        var path = Path()
                        path.move(to: point(fraction, from))
                        path.addLine(to: point(fraction, to))
                        context.stroke(path, with: .color(color), lineWidth: width)
                    }
                    let inner = radius - line / 2, outer = radius + line / 2
                    for hour in 0..<24 {
                        let main = hour % 6 == 0
                        tick(Double(hour) / 24, inner - 6, inner - (main ? 13 : 9), palette.muted.opacity(main ? 1 : 0.5), main ? 2 : 1)
                    }
                    for hour in showsHours ? [0, 6, 12, 18] : [] {
                        let text = Text(String(format: "%02d", hour)).font(.manrope(size * 0.045)).foregroundStyle(palette.muted)
                        context.draw(text, at: point(Double(hour) / 24, outer + size * 0.05))
                    }
                    for alarm in alarms {
                        guard let arc = Day.arc(from: alarm, to: alarm.addingTimeInterval(60), on: day, calendar) else { continue }
                        tick(arc.0, inner, outer, .white, min(2.5, size * 0.011))
                    }
                    if let now, let arc = Day.arc(from: now, to: now.addingTimeInterval(60), on: day, calendar) {
                        let dot = point(arc.0, radius)
                        context.fill(Path(ellipseIn: CGRect(x: dot.x - 6, y: dot.y - 6, width: 12, height: 12)), with: .color(.white))
                        context.stroke(Path(ellipseIn: CGRect(x: dot.x - 6, y: dot.y - 6, width: 12, height: 12)), with: .color(palette.background), lineWidth: 2)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)   // The same facts are in the text around it.
    }

    private func ring(_ arc: (Double, Double), _ radius: CGFloat, _ line: CGFloat) -> some View {
        Circle()
            .trim(from: arc.0, to: max(arc.1, arc.0 + 0.004))
            .stroke(style: StrokeStyle(lineWidth: line))
            .rotationEffect(.degrees(-90))
            .frame(width: radius * 2)
    }
}
