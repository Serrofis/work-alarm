import AppIntents
import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    var date: Date
    var snapshot: Snapshot?
    var show = DialContent.both
    var spot = OpenSpot.bothOff
    /// What to show while there is no data.
    var problem: String?
}

/// Entries for each hour and each moment something starts or ends, so countdowns and "next" stay right without the app.
enum Timelines {
    static func dates(_ snapshot: Snapshot?, now: Date) -> [Date] {
        let end = now.addingTimeInterval(86_400)
        let hour = Calendar.current.dateInterval(of: .hour, for: now)!.start
        var dates = Set((1...24).map { hour.addingTimeInterval(TimeInterval($0 * 3600)) })
        for event in snapshot?.events ?? [] { dates.formUnion([event.start, event.end]) }
        for alarm in snapshot?.alarms ?? [] { dates.insert(alarm.fireDate) }
        return [now] + dates.filter { $0 > now && $0 < end }.sorted()
    }

    static func timeline(pasted: String? = nil, show: DialContent = .both) async -> Timeline<Entry> {
        let reading = await WidgetSource.shared.read(pasted: pasted)
        let entries = dates(reading.snapshot, now: .now).map { Entry(date: $0, snapshot: reading.snapshot, show: show, problem: reading.problem) }
        return Timeline(entries: entries, policy: reading.readsHub ? .after(.now.addingTimeInterval(3600)) : .atEnd)
    }

    static func current(pasted: String? = nil, show: DialContent = .both, preview: Bool) async -> Entry {
        if preview { return Entry(date: .now, snapshot: sample, show: show) }
        let reading = await WidgetSource.shared.read(pasted: pasted)
        return Entry(date: .now, snapshot: reading.snapshot, show: show, problem: reading.problem)
    }

    static var sample: Snapshot {
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        func at(_ day: Int, _ hour: Double) -> Date { calendar.date(byAdding: .day, value: day, to: today)!.addingTimeInterval(hour * 3600) }
        var sample = Snapshot(saved: .now)
        sample.shifts = [0, 1, 4].map { Shift(start: at($0, 7), end: at($0, 15.5)) }
        sample.events = sample.shifts.map {
            CalendarEvent(eventID: "\($0.start)", calendarID: HubCalendar.personal, title: "Shift", location: "", notes: "From EM Shifts sheet", start: $0.start, end: $0.end, isAllDay: false, isRepeating: false)
        }
        sample.tasks = [TaskItem(id: "1", title: "Task", due: "", done: false)]
        sample.front = FrontPage(weather: .init(now: 14, code: "PartlyCloudyD"), steps: 6240, sleep: .init(asleep: 432), box: .init(ok: true),
                                 news: [.init(id: "1", title: "Newest headline", site: "A site you follow")])
        sample.alarms = AlarmPlanner.alarms(for: sample.shifts, now: .now)
        return sample
    }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: Timelines.sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let preview = context.isPreview
        Task { completion(await Timelines.current(preview: preview)) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task { completion(await Timelines.timeline()) }
    }
}

// MARK: The circle

enum DialContent: String, AppEnum {
    case events, tasks, both
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Dial contents"
    static let caseDisplayRepresentations: [DialContent: DisplayRepresentation] = [.events: "Events", .tasks: "Tasks", .both: "Events and tasks"]
}

struct DialOptions: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Day dial"
    @Parameter(title: "Show", default: .both) var show: DialContent
    /// Only for installs where the app and the widgets can't share data.
    @Parameter(title: "Key, if asked for") var key: String?
}

struct DialProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: Timelines.sample) }
    func snapshot(for options: DialOptions, in context: Context) async -> Entry {
        await Timelines.current(pasted: options.key, show: options.show, preview: context.isPreview)
    }
    func timeline(for options: DialOptions, in context: Context) async -> Timeline<Entry> {
        await Timelines.timeline(pasted: options.key, show: options.show)
    }
}

struct DialWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "dial", intent: DialOptions.self, provider: DialProvider()) { entry in
            Frame(entry: entry) { DialWidgetView(family: $1, entry: entry, snapshot: $0) }
        }
        .configurationDisplayName("Day dial")
        .description("Just the circle, with today's events, tasks or both.")
        .supportedFamilies([.systemSmall, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct DialWidgetView: View {
    var family: WidgetFamily
    var entry: Entry
    var snapshot: Snapshot

    var body: some View {
        let events = entry.show == .tasks ? [] : Day.events(snapshot.events, on: entry.date, .current)
        DayDial(day: entry.date, events: events, alarms: entry.show == .tasks ? [] : snapshot.alarms.map(\.fireDate), now: entry.date, showsHours: family == .systemLarge)
            .overlay { center(events).padding(family == .systemLarge ? 84 : 36) }
            .padding(family == .systemLarge ? 10 : 13)
    }

    @ViewBuilder private func center(_ events: [CalendarEvent]) -> some View {
        let current = events.first { !$0.isAllDay && $0.end > entry.date }
        let tasks = snapshot.openTasks
        if family == .systemLarge {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(events.filter { $0.end > entry.date }.prefix(entry.show == .both ? 2 : 4)) { event in
                    HStack(spacing: 7) {
                        Circle().fill(event.color).frame(width: 7, height: 7)
                        Text((event.isAllDay ? "" : event.start.clock + " ") + event.displayTitle).lineLimit(1)
                    }
                }
                if entry.show != .events { ForEach(tasks.prefix(entry.show == .both ? 2 : 4)) { TaskLine(task: $0, now: entry.date, showDue: false) } }
                if current == nil && (entry.show == .events || tasks.isEmpty) { Text("All clear").frame(maxWidth: .infinity) }
            }
            .font(.manrope(15))
        } else {
            VStack(spacing: 0) {
                if entry.show == .tasks {
                    Text("\(tasks.count)").font(.manrope(32, .semibold))
                    Text("to do").foregroundStyle(Color.sage)
                } else {
                    if let current {
                        Text(current.displayTitle).foregroundStyle(Color.sage).lineLimit(1)
                        Text(current.start > entry.date ? current.start.clock : "to " + current.end.clock).font(.manrope(20, .semibold)).lineLimit(1)
                    } else {
                        Text("Free").font(.manrope(20, .semibold))
                    }
                    if entry.show == .both && !tasks.isEmpty { Text("\(tasks.count) to do").foregroundStyle(Color.lime) }
                }
            }
            .font(.manrope(11))
            .minimumScaleFactor(0.6)
        }
    }
}

// MARK: Next shift, on the Home and Lock Screens

struct NextShiftWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "nextShift", provider: Provider()) { entry in
            Frame(entry: entry) { NextShiftView(family: $1, now: entry.date, snapshot: $0) }
        }
        .configurationDisplayName("Next shift")
        .description("When you work next, and the first alarm.")
        .supportedFamilies([.systemSmall, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

struct NextShiftView: View {
    var family: WidgetFamily
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        if let shift = snapshot.nextShift(after: now) {
            let day = shift.start.formatted(.dateTime.weekday(.abbreviated).day())
            let alarm = snapshot.nextAlarm(after: now).flatMap { $0.shiftStart == shift.start ? $0.fireDate.clock : nil }
            switch family {
            case .accessoryInline:
                Text("\(day), work at \(shift.start.clock)")
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text("shift").font(.caption2)
                        Text(short(shift.start.timeIntervalSince(now))).font(.headline)
                    }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text(day).font(.caption)
                    Text(shift.start.clock + "–" + shift.end.clock).font(.headline)
                    if let alarm { Text("Alarm \(alarm)").font(.caption) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next shift").font(.manrope(13)).foregroundStyle(Color.sage)
                    Text(shift.start.clock).font(.manrope(39, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(day).font(.manrope(15))
                    Text(shift.start, style: .relative).font(.manrope(13)).foregroundStyle(Color.sage).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(alarm.map { "Alarm \($0)" } ?? "No alarm").font(.manrope(14, .semibold)).foregroundStyle(alarm == nil ? Color.peach : .lime)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text("No shifts").font(family == .systemSmall ? .manrope(20, .semibold) : .headline)
        }
    }

    private func short(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds / 3600)
        return hours >= 48 ? "\(hours / 24)d" : hours >= 1 ? "\(hours)h" : "<1h"
    }
}

// MARK: Today and tasks

struct TaskLine: View {
    var task: TaskItem
    var now: Date
    var showDue = true

    var body: some View {
        Button(intent: ToggleTask(taskID: task.id)) {
            HStack(spacing: 8) {
                Image(systemName: "circle").foregroundStyle(Color.lime)
                Text(task.title).lineLimit(1)
                if showDue {
                    Spacer(minLength: 4)
                    Text(Day.dueLabel(task.due, now: now, .current).replacingOccurrences(of: "in ", with: "")).foregroundStyle(Color.sage)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mark \(task.title) as done")
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { entry in
            Frame(entry: entry) { snapshot, _ in TodayView(now: entry.date, snapshot: snapshot) }
        }
        .configurationDisplayName("Today")
        .description("Events, and tasks you can tick off.")
        .supportedFamilies([.systemMedium])
    }
}

struct TodayView: View {
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        let events = Day.events(snapshot.events, on: now, .current).filter { $0.end > now }
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(now, format: .dateTime.weekday(.abbreviated).day()).font(.manrope(17, .bold))
                Spacer()
                if let alarm = snapshot.nextAlarm(after: now) {
                    Text((Calendar.current.isDate(alarm.fireDate, inSameDayAs: now) ? "Alarm " : alarm.fireDate.formatted(.dateTime.weekday(.abbreviated)) + " alarm ") + alarm.fireDate.clock).foregroundStyle(Color.lime)
                }
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(events.prefix(3)) { event in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2).fill(event.color).frame(width: 4, height: 28)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(event.displayTitle).lineLimit(1)
                                Text(event.isAllDay ? "All day" : event.start.clock + "–" + event.end.clock).font(.manrope(11)).foregroundStyle(Color.sage)
                            }
                        }
                    }
                    if events.isEmpty { Text("Nothing left today").foregroundStyle(Color.sage) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(snapshot.openTasks.prefix(4)) { TaskLine(task: $0, now: now) }
                    if snapshot.openTasks.isEmpty { Text("No tasks").foregroundStyle(Color.sage) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .font(.manrope(13))
    }
}

struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tasks", provider: Provider()) { entry in
            Frame(entry: entry) { snapshot, _ in TasksWidgetView(now: entry.date, snapshot: snapshot) }
        }
        .configurationDisplayName("Tasks")
        .description("Tick them off right there.")
        .supportedFamilies([.systemSmall])
    }
}

struct TasksWidgetView: View {
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        let tasks = snapshot.openTasks
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("Tasks").font(.manrope(17, .bold))
                Spacer()
                Text("\(tasks.count)").font(.manrope(17, .bold)).foregroundStyle(Color.lime)
            }
            ForEach(tasks.prefix(4)) { TaskLine(task: $0, now: now) }
            if tasks.isEmpty { Text("All done").foregroundStyle(Color.sage) }
            Spacer(minLength: 0)
        }
        .font(.manrope(13))
    }
}

// MARK: Week and month

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "week", provider: Provider()) { entry in
            Frame(entry: entry) { snapshot, _ in WeekWidgetView(now: entry.date, snapshot: snapshot) }
        }
        .configurationDisplayName("My week")
        .description("The next seven days, with start times and days off.")
        .supportedFamilies([.systemMedium])
    }
}

struct WeekWidgetView: View {
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let days = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        let left = snapshot.shifts.filter { $0.start > now && $0.start < calendar.date(byAdding: .day, value: 7, to: today)! }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Next 7 days").font(.manrope(17, .bold))
                Spacer()
                Text(left == 1 ? "1 shift to go" : "\(left) shifts to go").foregroundStyle(Color.sage)
            }
            HStack(spacing: 5) {
                ForEach(days, id: \.self) { day in
                    let shift = snapshot.shifts.first { calendar.isDate($0.start, inSameDayAs: day) }
                    VStack(spacing: 5) {
                        Text(day, format: .dateTime.weekday(.abbreviated)).font(.manrope(11)).foregroundStyle(Color.sage)
                        Text(day, format: .dateTime.day()).font(.manrope(19, .bold)).foregroundStyle(shift == nil ? Color.sage : .cream)
                        Text(shift?.start.clock ?? "–").font(.manrope(12, .semibold)).foregroundStyle(shift == nil ? Color.sage : .lime)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(shift == nil ? Color.clear : .track, in: .rect(cornerRadius: 11))
                }
            }
        }
        .font(.manrope(13))
    }
}

struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "month", provider: Provider()) { entry in
            Frame(entry: entry) { snapshot, _ in MonthWidgetView(now: entry.date, snapshot: snapshot) }
        }
        .configurationDisplayName("Month")
        .description("All your shifts and days off this month.")
        .supportedFamilies([.systemLarge])
    }
}

struct MonthWidgetView: View {
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        let month = Calendar.current.dateInterval(of: .month, for: now)!
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(now, format: .dateTime.month(.wide)).font(.manrope(20, .bold))
                Spacer()
                Text(AlarmPlanner.hours(snapshot.events, from: month.start, to: month.end).formatted(.number.precision(.fractionLength(0...1))) + " h of work")
                    .font(.manrope(13)).foregroundStyle(Color.sage)
            }
            MonthGrid(month: now, events: snapshot.events, daysOff: Day.daysOff(snapshot.events, .current), bothOff: Set(snapshot.bothOff), selected: nil, cell: 38)
            Spacer(minLength: 0)
        }
    }
}

// MARK: Shared frame

/// The forest background, and what to show before the app has saved anything.
struct Frame<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    var entry: Entry
    @ViewBuilder var content: (Snapshot, WidgetFamily) -> Content

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                content(snapshot, family)
            } else {
                Text(entry.problem ?? WidgetSource.help)
                    .font(.manrope(13)).minimumScaleFactor(0.7).foregroundStyle(Color.sage).multilineTextAlignment(.center).padding(8)
            }
        }
        .foregroundStyle(Color.cream)
        .containerBackground(Color.forest, for: .widget)
    }
}
