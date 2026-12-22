import SwiftUI

struct DayView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Binding var day: Date
    @Binding var sheet: AppSheet?
    @State private var showDone = false

    private let calendar = Calendar.current

    var body: some View {
        let events = Day.events(store.events, on: day, calendar)
        let shiftStarts = Set(events.filter(\.isShift).map(\.start))
        let alarms = store.snapshot.alarms.filter { shiftStarts.contains($0.shiftStart) }
        Page(title: day.formatted(.dateTime.weekday(.abbreviated).day())) {
            Button("Search", systemImage: "magnifyingglass") { sheet = .search }.labelStyle(.iconOnly)
            Button("Calendars and settings", systemImage: "slider.horizontal.3") { sheet = .settings }.labelStyle(.iconOnly)
            Menu("Add", systemImage: "plus") {
                Button("Event", systemImage: "calendar") { sheet = .newEvent(day) }
                Button("Task", systemImage: "checkmark.circle") { sheet = .newTask }
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(palette.accent)
        } content: {
            HStack {
                Button("Day before", systemImage: "chevron.left") { step(-1) }.labelStyle(.iconOnly).frame(width: 44, height: 36, alignment: .leading)
                Spacer()
                Button(calendar.isDateInToday(day) ? "Today" : "Back to today") { day = calendar.startOfDay(for: .now) }
                    .foregroundStyle(calendar.isDateInToday(day) ? palette.muted : palette.accent)
                    .disabled(calendar.isDateInToday(day))
                Spacer()
                Button("Day after", systemImage: "chevron.right") { step(1) }.labelStyle(.iconOnly).frame(width: 44, height: 36, alignment: .trailing)
            }
            .foregroundStyle(palette.muted)

            TimelineView(.everyMinute) { context in
                DayDial(day: day, events: events, alarms: alarms.map(\.fireDate), now: calendar.isDateInToday(day) ? context.date : nil)
                    .overlay { DialText(day: day, shift: events.first(where: \.isShift), dayOff: store.daysOff.contains(Day.key(day, calendar)), now: context.date) }
            }
            .frame(maxWidth: 330)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
                if abs(drag.translation.width) > abs(drag.translation.height) { step(drag.translation.width < 0 ? 1 : -1) }
            })

            if !alarms.isEmpty {
                HStack {
                    Text("Alarms").foregroundStyle(palette.muted)
                    Spacer()
                    Text(alarms.map(\.fireDate.clock).joined(separator: "   ")).font(.manrope(17, .semibold))
                }
                .frame(minHeight: 46)
            }
            ForEach(events) { event in
                Button { sheet = .event(event) } label: { EventRow(event: event) }
            }
            if store.snapshot.bothOff.contains(Day.key(day, calendar)) {
                Label("You're both off", systemImage: "heart.fill").foregroundStyle(palette.heart).row()
            }
            if events.isEmpty {
                Text("No events").foregroundStyle(palette.muted).row()
            }

            TaskList(sheet: $sheet, showDone: $showDone).padding(.top, 22)
            ShoppingRow().padding(.top, 22)
        }
        .buttonStyle(.plain)
    }

    private func step(_ days: Int) { day = calendar.date(byAdding: .day, value: days, to: day)! }
}

/// The words in the middle of the dial.
struct DialText: View {
    @Environment(\.palette) private var palette
    var day: Date
    var shift: CalendarEvent?
    var dayOff: Bool
    var now: Date

    var body: some View {
        VStack(spacing: 3) {
            if let shift {
                if shift.end <= now {
                    big("Shift done")
                } else {
                    small(shift.start > now ? "Work in" : "Work ends in")
                    big(span((shift.start > now ? shift.start : shift.end).timeIntervalSince(now)))
                }
                Text(shift.start.clock + "–" + shift.end.clock).font(.manrope(16)).foregroundStyle(palette.accent)
            } else {
                big(dayOff ? "Day off" : "No shift")
            }
        }
        .padding(56)
    }

    private func small(_ text: String) -> some View { Text(text).font(.manrope(16)).foregroundStyle(palette.muted) }
    private func big(_ text: String) -> some View { Text(text).font(.manrope(35, .semibold)).lineLimit(1).minimumScaleFactor(0.5) }
}

struct TaskList: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Binding var sheet: AppSheet?
    @Binding var showDone: Bool
    @State private var pinned = false

    var body: some View {
        let open = store.snapshot.openTasks, done = TaskItem.ordered(store.snapshot.tasks.filter(\.done))
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Tasks").font(.manrope(19, .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(open.count) to do").foregroundStyle(palette.muted)
                if !open.isEmpty {
                    Button(pinned ? "Take off the Lock Screen" : "Show on the Lock Screen", systemImage: pinned ? "pin.fill" : "pin") {
                        Task {
                            if pinned { await ListCards.hide() } else { do { try await ListCards.showTasks(store.snapshot) } catch { store.show(error) } }
                            pinned = ListCards.isShowing
                        }
                    }
                    .labelStyle(.iconOnly).foregroundStyle(palette.accent).frame(width: 40, height: 40)
                }
            }
            .padding(.bottom, 8)
            .onAppear { pinned = ListCards.isShowing }
            ForEach(open) { row($0) }
            if !done.isEmpty {
                Button(showDone ? "Hide done" : "Show done (\(done.count))") { showDone.toggle() }.foregroundStyle(palette.muted).row()
                if showDone { ForEach(done) { row($0) } }
            }
        }
    }

    private func row(_ task: TaskItem) -> some View {
        HStack(spacing: 0) {
            Button { Task { await store.toggle(taskID: task.id) } } label: {
                Image(systemName: task.done ? "checkmark.circle.fill" : "circle").font(.system(size: 21)).foregroundStyle(palette.accent)
                    .frame(width: 34, height: 46, alignment: .leading).contentShape(.rect)
            }
            .accessibilityLabel(task.done ? "Mark \(task.title) as not done" : "Mark \(task.title) as done")
            Button { sheet = .task(task) } label: {
                HStack {
                    Text(task.title).strikethrough(task.done).lineLimit(2).multilineTextAlignment(.leading)
                    if task.shared ?? false { Image(systemName: "heart.fill").font(.caption).foregroundStyle(palette.heart).accessibilityLabel("Shared") }
                    Spacer()
                    let due = Day.dueLabel(task.due, now: .now, .current)
                    Text(due).foregroundStyle(due.hasSuffix("late") && !task.done ? palette.event : palette.muted)
                }
                .contentShape(.rect)
            }
        }
        .opacity(task.done ? 0.6 : 1)
        .row()
    }
}
