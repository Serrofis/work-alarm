#if DEBUG
import SwiftUI
import WidgetKit

extension Snapshot {
    /// Made-up data for screenshots, started with the -demo argument.
    static func demo(now: Date, _ calendar: Calendar) -> Snapshot {
        let today = calendar.startOfDay(for: now)
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.date(byAdding: .day, value: day, to: today)!)!
        }
        func event(_ id: String, _ from: Date, _ to: Date, _ title: String, _ calendarID: String = HubCalendar.personal, rota: Bool = false) -> CalendarEvent {
            CalendarEvent(eventID: id, calendarID: calendarID, title: title, location: "", notes: rota ? "From EM Shifts sheet" : "",
                          start: from, end: to, isAllDay: false, isRepeating: false)
        }
        let work = [1, 4, 5, 6, 8, 9, 12].map { day -> CalendarEvent in
            let hour = day == 4 ? 9 : 7
            return event("s\(day)", at(day, hour), at(day, hour + 8, 30), "EM Shift", rota: true)
        }
        var snapshot = Snapshot(saved: now, sheetRead: now)
        snapshot.events = work + [event("d", at(1, 18), at(1, 20), "Dinner", HubCalendar.together), event("g", at(2, 17), at(2, 18), "Gym")]
        snapshot.shifts = work.map { Shift(start: $0.start, end: $0.end) }
        snapshot.calendars = [HubCalendar(id: HubCalendar.personal, summary: "Personal"), HubCalendar(id: HubCalendar.together, summary: "Together", shared: true)]
        func due(_ day: Int) -> String { Day.key(at(day, 12), calendar) }
        snapshot.tasks = [TaskItem(id: "1", title: "Renew passport", due: due(2), done: false), TaskItem(id: "2", title: "Car service", due: due(5), done: false),
                          TaskItem(id: "3", title: "Plan the trip", due: "", done: false, shared: true), TaskItem(id: "4", title: "Pay rent", due: due(-1), done: true)]
        snapshot.bothOff = [due(3)]
        snapshot.alarms = AlarmPlanner.alarms(for: snapshot.shifts, now: now)
        return snapshot
    }
}

/// The widgets with what they read from the hub themselves, using the pasted key.
struct WidgetSourceGallery: View {
    var page = 1
    @State private var reading: WidgetSource.Reading?

    var body: some View {
        Group {
            if let snapshot = reading?.snapshot { WidgetGallery(page: page, snapshot: snapshot) } else { Text(reading?.problem ?? "Reading") }
        }
        .environment(\.palette, (Store.shared.settings.theme ?? .forest).palette)
        .task { reading = await WidgetSource.shared.read(pasted: Store.shared.widgetAccess?.code) }
    }
}

/// The Lock Screen pieces, for screenshots. The iPhone gives the widgets its own tint.
struct LockGallery: View {
    private let snapshot = Timelines.sample

    var body: some View {
        let now = Date.now
        let card = EventCard(id: "1", kind: .shared, title: "Dinner with a rather long name", start: now.addingTimeInterval(2530), end: now.addingTimeInterval(9730),
                             opens: now.addingTimeInterval(-1070), before: ["Home", "Rain from 17:00"], theme: .plum)
        let work = EventCard(id: "2", kind: .shift, title: "Work", start: now.addingTimeInterval(-19_080), end: now.addingTimeInterval(11_520),
                             opens: now.addingTimeInterval(-20_880), before: ["Last alarm 06:50"], after: "Dinner at 18:00", theme: .deepSea)
        VStack(spacing: 18) {
            Text(LockLine.text(snapshot, now: now)).font(.headline)
            HStack(spacing: 12) { ForEach([LockCircle.work, .tasks, .slept, .steps], id: \.self, content: circle) }
            HStack(spacing: 12) { ForEach([LockCircle.temperature, .bothOff, .mail], id: \.self, content: circle) }
            HStack(spacing: 12) {
                LockWeekView(now: now, snapshot: snapshot).frame(width: 150, height: 66)
                LockNextView(now: now, snapshot: snapshot).frame(width: 150, height: 66)
            }
            Group {
                LiveCardView(card: card, started: false)
                LiveCardView(card: work, started: true)
            }
            .clipShape(.rect(cornerRadius: 24))
            .frame(width: 343)
            Group {
                TimerCardView(name: "Laundry", id: UUID(), countdown: .init(totalCountdownDuration: 3600, previouslyElapsedDuration: 0, startDate: now.addingTimeInterval(-1300), fireDate: now.addingTimeInterval(2300)), palette: .champagne)
                ListCardView(title: "Due today", state: .init(items: [.init(id: "1", title: "Call the bank"), .init(id: "2", title: "Renew passport"), .init(id: "3", title: "Water the plants")], left: 5, theme: .oxblood)) { ToggleTask(taskID: $0) }
            }
            .clipShape(.rect(cornerRadius: 24))
            .frame(width: 343)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x31485A))
    }

    private func circle(_ show: LockCircle) -> some View {
        LockCircleView(show: show, now: .now, snapshot: snapshot).frame(width: 66, height: 66)
    }
}

/// The widgets at their real sizes, for screenshots.
struct WidgetGallery: View {
    @Environment(\.palette) private var palette
    var page: Int
    var snapshot = Store.shared.snapshot
    private let tomorrow = Calendar.current.startOfDay(for: .now).addingTimeInterval(29 * 3600)

    var body: some View {
        VStack(spacing: 16) {
            if page == 1 {
                HStack(spacing: 24) { dial(.both, .systemSmall); dial(.tasks, .systemSmall) }
                HStack(spacing: 24) { card(170, 170) { NextShiftView(family: .systemSmall, now: .now, snapshot: snapshot) }; card(170, 170) { TasksWidgetView(now: .now, snapshot: snapshot) } }
                card(364, 170) { TodayView(now: tomorrow, snapshot: snapshot) }
                card(364, 170) { WeekWidgetView(now: .now, snapshot: snapshot) }
            } else if page == 3 {   // The iPhone 12 mini's sizes, the smallest there are.
                FrontPageView(now: .now, snapshot: snapshot, spot: .bothOff).frame(width: 329, height: 345).background(palette.backdrop).clipShape(.rect(cornerRadius: 22))
                NewsWidgetView(now: .now, snapshot: snapshot).frame(width: 329, height: 155).background(palette.backdrop).clipShape(.rect(cornerRadius: 22))
            } else {
                dial(.both, .systemLarge)
                card(364, 382) { MonthWidgetView(now: .now, snapshot: snapshot) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.gray)
        .foregroundStyle(palette.text)
    }

    private func dial(_ show: DialContent, _ family: WidgetFamily) -> some View {
        let large = family == .systemLarge
        return DialWidgetView(family: family, entry: Entry(date: tomorrow, snapshot: snapshot, show: show), snapshot: snapshot)
            .frame(width: large ? 364 : 170, height: large ? 382 : 170).background(palette.backdrop, in: .rect(cornerRadius: 26))
    }
    private func card(_ width: CGFloat, _ height: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        content().padding(16).frame(width: width, height: height).background(palette.backdrop, in: .rect(cornerRadius: 26))
    }
}
#endif
