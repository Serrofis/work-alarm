import SwiftUI

enum AppTab: String { case day, week, month, alarms }

/// What is open on top of the tabs.
enum AppSheet: Identifiable {
    case newEvent(Date), event(CalendarEvent), newTask, task(TaskItem), search, settings

    var id: String {
        switch self {
        case .newEvent: "newEvent"
        case let .event(event): event.id
        case .newTask: "newTask"
        case let .task(task): task.id
        case .search: "search"
        case .settings: "settings"
        }
    }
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
    @State private var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .day
    @State private var day = RootView.firstDay
    @State private var sheet: AppSheet?

    var body: some View {
        TabView(selection: $tab) {
            Tab("Day", systemImage: "circle.dashed", value: .day) { DayView(day: $day, sheet: $sheet) }
            Tab("Week", systemImage: "list.bullet", value: .week) { WeekView(day: $day, tab: $tab) }
            Tab("Month", systemImage: "calendar", value: .month) { MonthView(day: $day, sheet: $sheet) }
            Tab("Alarms", systemImage: "alarm", value: .alarms) { AlarmsView() }
        }
        .tint(.lime)
        .foregroundStyle(Color.cream)
        .font(.manrope(17))
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case let .newEvent(day): EventEditor(event: nil, day: day)
                case let .event(event): EventEditor(event: event, day: event.start)
                case .newTask: TaskEditor(task: nil)
                case let .task(task): TaskEditor(task: task)
                case .search: SearchView(day: $day, tab: $tab)
                case .settings: SettingsView()
                }
            }
            .preferredColorScheme(.dark)
            .tint(.lime)
        }
        .onChange(of: day) { Task { await store.show(month: day) } }
    }
}

/// The shared frame of each tab: forest background, title and anything that needs attention.
struct Page<Trailing: View, Content: View>: View {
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
                    Label(problem, systemImage: "exclamationmark.triangle").notice(.peach)
                } else if let connection = store.connection, !connection.opensCalendar {
                    Label("Only your shifts are connected. To add events and tasks, tap Connect iPhone app in the web calendar's menu.", systemImage: "link").notice(.lime)
                }
                if !store.shiftChanges.isEmpty {
                    Button { store.shiftChanges = [] } label: {
                        Label("Your shifts changed\n" + store.shiftChanges.joined(separator: "\n"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .notice(.lime)
                    .accessibilityHint("Dismisses this")
                }
                content
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Color.forest)
        .refreshable { await store.sync() }
    }
}

extension View {
    func notice(_ color: Color) -> some View {
        font(.manrope(15))
            .foregroundStyle(color)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.raised, in: .rect(cornerRadius: 14))
            .padding(.bottom, 14)
    }
    /// A row on a hairline, tall enough to tap.
    func row() -> some View {
        frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .contentShape(.rect)
            .overlay(alignment: .top) { Color.hairline.frame(height: 1) }
    }
}

struct EventRow: View {
    var event: CalendarEvent

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(event.color).frame(width: 10, height: 10)
            Text(event.displayTitle).lineLimit(1)
            if event.isShared { Image(systemName: "heart.fill").font(.caption).foregroundStyle(Color.rose).accessibilityLabel("Shared") }
            Spacer()
            Text(event.isAllDay ? "All day" : event.start.clock + "–" + event.end.clock).foregroundStyle(Color.sage)
        }
        .row()
    }
}
