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
        VStack(spacing: 18) {
            Text(LockLine.text(snapshot, now: now)).font(.headline)
            HStack(spacing: 12) { ForEach([LockCircle.work, .tasks, .slept, .steps], id: \.self, content: circle) }
            HStack(spacing: 12) { ForEach([LockCircle.temperature, .bothOff, .mail], id: \.self, content: circle) }
            HStack(spacing: 12) {
                LockWeekView(now: now, snapshot: snapshot).frame(width: 150, height: 66)
                LockNextView(now: now, snapshot: snapshot).frame(width: 150, height: 66)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x31485A))
    }

    private func circle(_ show: LockCircle) -> some View {
        LockCircleView(show: show, now: .now, snapshot: snapshot).frame(width: 66, height: 66)
    }
}

/// The live card with one thing on it and with several, as wide as on the iPhone 12 mini.
struct CardGallery: View {
    var together: Bool

    var body: some View {
        let now = Date.now
        func event(_ kind: EventCard.Kind, _ title: String, _ start: Double, _ end: Double, _ opens: Double, _ before: [String] = []) -> EventCard {
            EventCard(id: title, kind: kind, title: title, start: now.addingTimeInterval(start), end: now.addingTimeInterval(end), opens: now.addingTimeInterval(opens), before: before)
        }
        let work = event(.shift, "Work", -19_080, 11_520, -20_880), early = event(.shift, "Work", 1130, 31_000, -670, ["Last alarm 06:50"])
        let dentist = event(.event, "Dentist", 2530, 5230, -1070, ["Kifisias 12"]), dinner = event(.shared, "Dinner with a rather long name", 23_130, 29_130, 19_530, ["Home"])
        let laundry = BoardTimer(id: UUID(), name: "Laundry", started: now.addingTimeInterval(-1300), rings: now.addingTimeInterval(2300))
        let tasks = BoardList(items: [.init(id: "1", title: "Pay the rent", done: true), .init(id: "2", title: "Call the bank"), .init(id: "3", title: "Renew passport")], left: 2, dueOnly: true)
        let shopping = BoardList(items: ["Milk", "Eggs", "Tomatoes", "Bread", "Coffee", "Frozen vegetables"].map { .init(id: $0, title: $0, done: $0 == "Milk") }, left: 5)
        let boards = together ? [
            Board(from: now, events: [work, dinner]), Board(from: now, events: [early], timers: [laundry]), Board(from: now, events: [dentist], shopping: shopping),
            Board(from: now, events: [work], timers: [laundry], shopping: shopping), Board(from: now, events: [work, dinner], timers: [laundry], tasks: tasks, shopping: shopping),
        ] : [
            Board(from: now, events: [early]), Board(from: now, events: [dentist]), Board(from: now, events: [event(.sleep, "Sleep", 2760, 31_560, -840)]),
            Board(from: now, timers: [laundry]), Board(from: now, tasks: tasks), Board(from: now, shopping: shopping),
        ]
        return VStack(spacing: 14) {
            ForEach(boards, id: \.self) { BoardView(board: $0).clipShape(.rect(cornerRadius: 24)).frame(width: 347) }
        }
        .fixedSize()
        .scaleEffect(0.88)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x31485A))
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
