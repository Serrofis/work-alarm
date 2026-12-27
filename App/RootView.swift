import SwiftUI

enum AppTab: String { case day, week, month, alarms, shopping }

/// What is open on top of the tabs.
enum AppSheet: Identifiable {
    case newEvent(Date), event(CalendarEvent), newTask, task(TaskItem), search, settings, assistant(listening: Bool)

    var id: String {
        switch self {
        case .newEvent: "newEvent"
        case let .event(event): event.id
        case .newTask: "newTask"
        case let .task(task): task.id
        case .search: "search"
        case .settings: "settings"
        case let .assistant(listening): "assistant\(listening)"
        }
    }
}

/// Carries a tap on a Lock Screen button to the screens.
@MainActor
final class Router: ObservableObject {
    static let shared = Router()
    @Published var part: AppPart?
}

struct RootView: View {
    private static var firstDay: Date {
        #if DEBUG
        let offset = UserDefaults.standard.integer(forKey: "offset")   // For screenshots: -offset 1 opens tomorrow.
        #else
        let offset = 0
        #endif
        return Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: offset, to: .now)!)
    }

    @ObservedObject private var store = Store.shared
    @ObservedObject private var router = Router.shared
    private var palette: Palette { store.settings.theme?.palette ?? .forest }
    @State private var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .day
    @State private var day = RootView.firstDay
    @State private var sheet: AppSheet? = {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "sheet") == "settings" { return .settings }   // For screenshots.
        if UserDefaults.standard.string(forKey: "sheet") == "assistant" { return .assistant(listening: false) }
        #endif
        return nil
    }()

    var body: some View {
        TabView(selection: $tab) {
            Tab("Day", systemImage: "circle.dashed", value: .day) { DayView(day: $day, sheet: $sheet) }
            Tab("Week", systemImage: "list.bullet", value: .week) { WeekView(day: $day, tab: $tab) }
            Tab("Month", systemImage: "calendar", value: .month) { MonthView(day: $day, sheet: $sheet) }
            Tab("Alarms", systemImage: "alarm", value: .alarms) { AlarmsView() }
            Tab("Shopping", systemImage: "cart", value: .shopping) { ShoppingView() }
        }
        .tabViewBottomAccessory { AssistantBar { sheet = .assistant(listening: $0) } }
        .tint(palette.accent)
        .foregroundStyle(palette.text)
        .font(.manrope(17))
        .environment(\.palette, palette)
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case let .newEvent(day): EventEditor(event: nil, day: day)
                case let .event(event): EventEditor(event: event, day: event.start)
                case .newTask: TaskEditor(task: nil)
                case let .task(task): TaskEditor(task: task)
                case .search: SearchView(day: $day, tab: $tab)
                case .settings: SettingsView()
                case let .assistant(listening): AssistantView(listens: listening)
                }
            }
            .preferredColorScheme(.dark)
            .tint(palette.accent)
            .environment(\.palette, palette)
        }
        .onChange(of: router.part, initial: true) { _, part in
            guard let part else { return }
            router.part = nil
            switch part {
            case .newTask: sheet = .newTask
            case .assistant: sheet = .assistant(listening: false)
            case .dictate: sheet = .assistant(listening: true)
            case .calendar:
                sheet = nil
                day = Calendar.current.startOfDay(for: .now)
                tab = .day
            }
        }
        .onChange(of: day) { Task { await store.show(month: day) } }
    }
}

/// The shared frame of each tab: forest background, title and anything that needs attention.
struct Page<Trailing: View, Content: View>: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    var title: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 18) {
                    Text(title).font(.manrope(29, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    trailing
                }
                .frame(minHeight: 44)
                .padding(.bottom, 8)
                if let problem = store.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").notice(palette.event)
                } else if let connection = store.connection, !connection.opensCalendar {
                    Label("Only your shifts are connected. To add events and tasks, tap Connect iPhone app in the web calendar's menu.", systemImage: "link").notice(palette.accent)
                }
                if !store.shiftChanges.isEmpty {
                    Button { store.shiftChanges = [] } label: {
                        Label("Your shifts changed\n" + store.shiftChanges.joined(separator: "\n"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .notice(palette.accent)
                    .accessibilityHint("Dismisses this")
                }
                content
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(palette.backdrop.ignoresSafeArea())
        .refreshable { await store.sync() }
    }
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

struct EventRow: View {
    @Environment(\.palette) private var palette
    var event: CalendarEvent

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(palette.color(event)).frame(width: 10, height: 10)
            Text(event.displayTitle).lineLimit(1)
            if event.isShared { Image(systemName: "heart.fill").font(.caption).foregroundStyle(palette.heart).accessibilityLabel("Shared") }
            Spacer()
            Text(event.isAllDay ? "All day" : event.start.clock + "–" + event.end.clock).foregroundStyle(palette.muted)
        }
        .row()
    }
}
