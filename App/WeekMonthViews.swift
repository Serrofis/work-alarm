import SwiftUI

func hoursText(_ hours: Double) -> String { hours.formatted(.number.precision(.fractionLength(0...1))) + " h" }

struct WeekView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Binding var day: Date
    @Binding var tab: AppTab
    private let calendar = Calendar.current

    var body: some View {
        let monday = Day.monday(day, calendar)
        let days = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: monday)! }
        let next = calendar.date(byAdding: .day, value: 7, to: monday)!
        let off = store.daysOff
        Page(title: "Week \(calendar.component(.weekOfYear, from: days[3]))") {
            Button("Week before", systemImage: "chevron.left") { step(-7) }.labelStyle(.iconOnly)
            Button("Week after", systemImage: "chevron.right") { step(7) }.labelStyle(.iconOnly)
        } content: {
            HStack {
                Text(days[0].formatted(.dateTime.day().month()) + " – " + days[6].formatted(.dateTime.day().month()))
                Spacer()
                Text(hoursText(AlarmPlanner.hours(store.snapshot.events, from: monday, to: next)) + " of work")
            }
            .foregroundStyle(palette.muted)
            .padding(.bottom, 12)
            ForEach(days, id: \.self) { date in
                Button {
                    day = date
                    tab = .day
                } label: { WeekRow(date: date, events: Day.events(store.events, on: date, calendar), dayOff: off.contains(Day.key(date, calendar))) }
            }
        }
        .buttonStyle(.plain)
    }

    private func step(_ days: Int) { day = calendar.date(byAdding: .day, value: days, to: day)! }
}

private struct WeekRow: View {
    @Environment(\.palette) private var palette
    var date: Date
    var events: [CalendarEvent]
    var dayOff: Bool

    var body: some View {
        let shift = events.first(where: \.isShift)
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                Text(date, format: .dateTime.weekday(.abbreviated)).font(.manrope(14)).foregroundStyle(palette.muted)
                Text(date, format: .dateTime.day()).font(.manrope(25, .semibold))
                    .foregroundStyle(Calendar.current.isDateInToday(date) ? palette.accent : shift == nil ? palette.muted : palette.text)
            }
            .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 7) {
                if let shift {
                    Text(shift.start.clock + "–" + shift.end.clock).font(.manrope(17, .semibold))
                    ShiftBar(shift: shift, date: date)
                } else if dayOff {
                    Text("Day off").foregroundStyle(palette.muted)
                }
                ForEach(events.filter { !$0.isRota }) { event in
                    HStack(spacing: 8) {
                        Circle().fill(palette.color(event)).frame(width: 7, height: 7)
                        Text((event.isAllDay ? "" : event.start.clock + " ") + event.displayTitle).font(.manrope(15)).lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 76, alignment: .top)
        .row()
    }
}

/// The shift against the whole day, from midnight to midnight.
struct ShiftBar: View {
    @Environment(\.palette) private var palette
    var shift: CalendarEvent
    var date: Date

    var body: some View {
        GeometryReader { geometry in
            let arc = Day.arc(from: shift.start, to: shift.end, on: date, .current) ?? (0, 0)
            Capsule().fill(palette.track)
            Capsule().fill(LinearGradient(colors: [palette.accent, palette.accentDeep], startPoint: .leading, endPoint: .trailing))
                .frame(width: geometry.size.width * (arc.1 - arc.0))
                .offset(x: geometry.size.width * arc.0)
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

struct MonthView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Binding var day: Date
    @Binding var sheet: AppSheet?
    private let calendar = Calendar.current

    var body: some View {
        let month = calendar.dateInterval(of: .month, for: day)!
        let events = Day.events(store.events, on: day, calendar)
        Page(title: day.formatted(.dateTime.month(.wide).year())) {
            Button("Month before", systemImage: "chevron.left") { step(-1) }.labelStyle(.iconOnly)
            Button("Month after", systemImage: "chevron.right") { step(1) }.labelStyle(.iconOnly)
        } content: {
            Text(hoursText(AlarmPlanner.hours(store.snapshot.events, from: month.start, to: month.end)) + " of work")
                .foregroundStyle(palette.muted).padding(.bottom, 12)
            MonthGrid(month: day, events: store.events, daysOff: store.daysOff, bothOff: Set(store.snapshot.bothOff), selected: day, cell: 44) { day = $0 }
            HStack(spacing: 20) {
                Label { Text("Shift") } icon: { RoundedRectangle(cornerRadius: 4).fill(palette.accent).frame(width: 14, height: 14) }
                Label { Text("Day off") } icon: { RoundedRectangle(cornerRadius: 4).stroke(palette.muted, lineWidth: 1.5).frame(width: 14, height: 14) }
                if !store.snapshot.bothOff.isEmpty { Label { Text("Both off") } icon: { Image(systemName: "heart.fill").foregroundStyle(palette.heart) } }
            }
            .font(.manrope(14)).foregroundStyle(palette.muted).padding(.vertical, 16)
            Text(day, format: .dateTime.weekday(.wide).day().month(.wide)).font(.manrope(19, .bold)).padding(.bottom, 8)
            ForEach(events) { event in
                Button { sheet = .event(event) } label: { EventRow(event: event) }
            }
            if events.isEmpty { Text("No events").foregroundStyle(palette.muted).row() }
        }
        .buttonStyle(.plain)
    }

    private func step(_ months: Int) {
        let first = calendar.dateInterval(of: .month, for: day)!.start
        let target = calendar.date(byAdding: .month, value: months, to: first)!
        day = calendar.isDate(target, equalTo: .now, toGranularity: .month) ? calendar.startOfDay(for: .now) : target
    }
}
