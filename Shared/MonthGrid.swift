import SwiftUI

/// A month from Monday, with shifts filled in, days off outlined and dots for other events.
struct MonthGrid: View {
    @Environment(\.palette) private var palette
    var month: Date
    var events: [CalendarEvent]
    var daysOff: Set<String>
    var bothOff: Set<String>
    var selected: Date?
    var cell: CGFloat
    var tap: ((Date) -> Void)?

    private let calendar = Calendar.current

    var body: some View {
        let shifts = Set(events.filter(\.isShift).map { Day.key($0.start, calendar) })
        let busy = Set(events.filter { !$0.isRota }.map { Day.key($0.start, calendar) })
        let days = Day.monthGrid(month, calendar)
        Grid(horizontalSpacing: 5, verticalSpacing: 5) {
            GridRow {
                ForEach(0..<7, id: \.self) { column in
                    Text(calendar.shortStandaloneWeekdaySymbols[(column + 1) % 7]).font(.manrope(12)).foregroundStyle(palette.muted)
                }
            }
            ForEach(0..<days.count / 7, id: \.self) { week in
                GridRow {
                    ForEach(0..<7, id: \.self) { column in
                        if let date = days[week * 7 + column] {
                            let key = Day.key(date, calendar)
                            let look = square(date, shift: shifts.contains(key), off: daysOff.contains(key), both: bothOff.contains(key), busy: busy.contains(key))
                            if let tap { Button { tap(date) } label: { look }.buttonStyle(.plain) } else { look }
                        } else {
                            Color.clear.frame(height: cell)
                        }
                    }
                }
            }
        }
    }

    private func square(_ date: Date, shift: Bool, off: Bool, both: Bool, busy: Bool) -> some View {
        let isSelected = selected.map { calendar.isDate($0, inSameDayAs: date) } ?? false
        let box = RoundedRectangle(cornerRadius: cell * 0.24)
        return Text(date, format: .dateTime.day())
            .font(.manrope(cell * 0.38, shift || calendar.isDateInToday(date) ? .bold : .medium))
            .foregroundStyle(shift ? palette.background : calendar.isDateInToday(date) ? palette.accent : palette.text)
            .frame(maxWidth: .infinity, minHeight: cell, maxHeight: cell)
            .background(shift ? palette.accent : .clear, in: box)
            .overlay { if off { box.strokeBorder(palette.track, lineWidth: 2) } }
            .overlay { if isSelected { box.strokeBorder(Color.white, lineWidth: 2.5) } }
            .overlay(alignment: .bottom) {
                if both { Image(systemName: "heart.fill").font(.system(size: cell * 0.17)).foregroundStyle(palette.heart).padding(.bottom, 3) }
                else if busy { Circle().fill(shift ? palette.background : palette.event).frame(width: 5, height: 5).padding(.bottom, 4) }
            }
            .contentShape(.rect)
            .accessibilityElement()
            .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)) + (shift ? ", shift" : off ? ", day off" : "") + (busy ? ", has events" : ""))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
