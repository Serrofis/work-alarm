import AppIntents
import SwiftUI
import WidgetKit

// MARK: The line above the clock

struct LockLineWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "lockLine", intent: ColourOptions.self, provider: Provider()) { entry in
            Frame(entry: entry) { snapshot, _ in Text(LockLine.text(snapshot, now: entry.date)) }
        }
        .configurationDisplayName("Weather and work")
        .description("The temperature, then rain or your next shift.")
        .supportedFamilies([.accessoryInline])
    }
}

enum LockLine {
    static func text(_ snapshot: Snapshot, now: Date) -> String {
        let weather = snapshot.front?.fresh(at: now, .current).weather
        var parts = weather.map { ["\(Int($0.now.rounded()))°"] } ?? []
        if let rain = weather?.rainFrom.flatMap(Day.instant), Calendar.current.isDate(rain, inSameDayAs: now) {
            parts.append(rain <= now ? "rain" : "rain from \(rain.clock)")
        } else if let shift = snapshot.nextShift(after: now) {
            parts.append("work \(shift.start.formatted(.dateTime.weekday(.abbreviated))) \(shift.start.clock)")
        }
        return parts.isEmpty ? "Nothing planned" : parts.joined(separator: ", ")
    }
}

// MARK: Circles

enum LockCircle: String, AppEnum {
    case work, tasks, slept, steps, temperature, bothOff, mail
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Circle"
    static let caseDisplayRepresentations: [LockCircle: DisplayRepresentation] = [
        .work: "Day dial, time to work", .tasks: "Tasks to do", .slept: "Slept last night", .steps: "Steps today",
        .temperature: "Temperature", .bothOff: "Days until you're both off", .mail: "Unread mail",
    ]
}

struct LockCircleOptions: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Circle"
    @Parameter(title: "Show", default: .work) var show: LockCircle
}

struct LockCircleProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: Timelines.sample) }
    func snapshot(for options: LockCircleOptions, in context: Context) async -> Entry {
        var entry = await Timelines.current(colours: .app, preview: context.isPreview)
        entry.circle = options.show
        return entry
    }
    func timeline(for options: LockCircleOptions, in context: Context) async -> Timeline<Entry> {
        let timeline = await Timelines.timeline(colours: .app)
        let entries = timeline.entries.map { entry in
            var entry = entry
            entry.circle = options.show
            return entry
        }
        return Timeline(entries: entries, policy: timeline.policy)
    }
}

struct LockCircleWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "lockCircle", intent: LockCircleOptions.self, provider: LockCircleProvider()) { entry in
            Frame(entry: entry) { snapshot, _ in LockCircleView(show: entry.circle, now: entry.date, snapshot: snapshot) }
        }
        .configurationDisplayName("Circle")
        .description("Time to work, tasks, sleep, steps and more. Tap it after adding to choose.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct LockCircleView: View {
    var show: LockCircle
    var now: Date
    var snapshot: Snapshot
    private let calendar = Calendar.current

    var body: some View {
        let front = snapshot.front?.fresh(at: now, calendar)
        switch show {
        case .work: work
        case .tasks: value("\(snapshot.openTasks.count)", "checkmark.circle", "Tasks to do")
        case .slept: ring(front?.sleep.map { Double($0.asleep) / 480 }, front?.sleep.map { String(format: "%d:%02d", $0.asleep / 60, $0.asleep % 60) }, "bed.double.fill", "Slept")
        case .steps: ring(front?.steps.map { Double($0) / 10_000 }, front?.steps.map { $0 >= 1000 ? String(format: "%.1fk", Double($0) / 1000) : "\($0)" }, "figure.walk", "Steps")
        case .temperature: value(front?.weather.map { "\(Int($0.now.rounded()))°" } ?? "–", "thermometer.medium", "Temperature")
        case .bothOff:
            let days = snapshot.nextBothOff(from: now, calendar).map { calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: $0).day! }
            value(days.map { $0 == 0 ? "now" : "\($0)d" } ?? "–", "heart.fill", "Days until you're both off")
        case .mail: value(front?.unreadMail.map(String.init) ?? "–", "envelope.fill", "Unread mail")
        }
    }

    private var work: some View {
        ZStack {
            AccessoryWidgetBackground()
            Circle().stroke(.primary.opacity(0.25), lineWidth: 5).padding(3)
            ForEach(Day.ahead(snapshot.events, now: now, calendar)) { event in
                if let arc = Day.arc(from: event.start, to: event.end, on: now, calendar) {
                    Circle().trim(from: arc.0, to: max(arc.1, arc.0 + 0.01)).stroke(.primary.opacity(event.isRota ? 1 : 0.6), lineWidth: 5)
                        .rotationEffect(.degrees(-90)).padding(3)
                }
            }
            VStack(spacing: -1) {
                if let shift = snapshot.nextShift(after: now) {
                    let hours = Int(shift.start.timeIntervalSince(now) / 3600)
                    Text(hours >= 48 ? "\(hours / 24)d" : hours >= 1 ? "\(hours)h" : "<1h").font(.manrope(17, .bold))
                    Text("to work").font(.manrope(8, .semibold))
                } else {
                    Text("Free").font(.manrope(13, .bold))
                }
            }
        }
        .widgetAccentable()
    }

    private func value(_ text: String, _ image: String, _ label: String) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: image).font(.system(size: 13, weight: .semibold))
                Text(text).font(.manrope(19, .bold)).minimumScaleFactor(0.6).lineLimit(1)
            }
            .padding(6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(text)")
    }

    /// Full at eight hours of sleep, or ten thousand steps.
    private func ring(_ part: Double?, _ text: String?, _ image: String, _ label: String) -> some View {
        Gauge(value: min(max(part ?? 0, 0), 1)) {
            Image(systemName: image)
        } currentValueLabel: {
            VStack(spacing: 0) {
                Image(systemName: image).font(.system(size: 10, weight: .semibold))
                Text(text ?? "–").font(.manrope(14, .bold)).minimumScaleFactor(0.6).lineLimit(1)
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(text ?? "unknown")")
    }
}

// MARK: Wide ones

struct LockWeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "lockWeek", intent: ColourOptions.self, provider: Provider()) { entry in
            Frame(entry: entry) { snapshot, _ in LockWeekView(now: entry.date, snapshot: snapshot) }
        }
        .configurationDisplayName("Seven days")
        .description("Which of the next seven days you work.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct LockWeekView: View {
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let days = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        let working = days.map { day in snapshot.shifts.contains { calendar.isDate($0.start, inSameDayAs: day) } }
        let count = working.filter { $0 }.count
        VStack(alignment: .leading, spacing: 6) {
            Text(count == 1 ? "1 shift in 7 days" : "\(count) shifts in 7 days").font(.manrope(14, .bold)).minimumScaleFactor(0.8).lineLimit(1)
            HStack(spacing: 0) {
                ForEach(days.indices, id: \.self) { index in
                    VStack(spacing: 3) {
                        Text(days[index], format: .dateTime.weekday(.narrow)).font(.manrope(11, .semibold))
                        ZStack {
                            Circle().strokeBorder(.primary.opacity(0.5), lineWidth: 1.5)
                            if working[index] { Circle() }
                        }
                        .frame(width: 12, height: 12)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(days[index].formatted(.dateTime.weekday(.wide)) + (working[index] ? ", work" : ", free"))
                }
            }
        }
        .widgetAccentable()
    }
}

struct LockNextWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "lockNext", intent: ColourOptions.self, provider: Provider()) { entry in
            Frame(entry: entry) { snapshot, _ in LockNextView(now: entry.date, snapshot: snapshot) }
        }
        .configurationDisplayName("Next up")
        .description("Your next event and the first tasks.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct LockNextView: View {
    var now: Date
    var snapshot: Snapshot

    var body: some View {
        let hides = snapshot.hidesNames ?? false
        let tasks = snapshot.openTasks
        VStack(alignment: .leading, spacing: 2) {
            if let event = snapshot.comingUp(after: now, .current).first {
                let day = Calendar.current.isDate(event.start, inSameDayAs: now) || event.start < now ? "" : event.start.formatted(.dateTime.weekday(.abbreviated)) + " "
                let time = event.isAllDay ? "" : event.start <= now ? "To \(event.end.clock) " : event.start.clock + " "
                Text(day + time + (event.isRota ? "Work" : hides ? "Event" : event.displayTitle)).font(.manrope(14, .bold)).widgetAccentable()
            } else {
                Text("Nothing planned").font(.manrope(14, .bold))
            }
            if hides || tasks.isEmpty {
                Text(tasks.isEmpty ? "No tasks" : tasks.count == 1 ? "1 task to do" : "\(tasks.count) tasks to do")
            } else {
                ForEach(tasks.prefix(2)) { Label($0.title, systemImage: "circle").labelStyle(LockTask()) }
            }
        }
        .font(.manrope(13))
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LockTask: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 10))
            configuration.title
        }
    }
}

// MARK: The corner buttons, also for Control Center

/// Opens a part of the app. It runs inside the app, which has to be opened for it.
struct OpenPart: AppIntent {
    static let title: LocalizedStringResource = "Open Work Alarm"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Part") var part: String

    init() {}
    init(_ part: AppPart) { self.part = part.rawValue }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        Router.shared.part = AppPart(rawValue: part)
        #endif
        return .result()
    }
}

enum AppPart: String {
    case newTask, calendar, assistant
    /// The assistant, listening.
    case dictate
}

struct AddTaskControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "addTask") {
            ControlWidgetButton(action: OpenPart(.newTask)) { Label("Add task", systemImage: "checklist") }
        }
        .displayName("Add task")
        .description("Opens Work Alarm with a new task.")
    }
}

struct CalendarControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "openCalendar") {
            ControlWidgetButton(action: OpenPart(.calendar)) { Label("Open calendar", systemImage: "calendar") }
        }
        .displayName("Open calendar")
        .description("Opens today in Work Alarm.")
    }
}
