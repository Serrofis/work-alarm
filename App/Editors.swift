import SwiftUI

struct EventEditor: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    var event: CalendarEvent?
    @State private var draft: EventDraft
    @State private var reminder: Int?
    @State private var busy = false
    @State private var confirming = false

    init(event: CalendarEvent?, day: Date) {
        self.event = event
        let calendar = Calendar.current
        if let event {
            let end = event.isAllDay ? calendar.date(byAdding: .day, value: -1, to: event.end)! : event.end
            _draft = State(initialValue: EventDraft(title: event.title, location: event.location, notes: event.notes, start: event.start,
                                                    end: end, isAllDay: event.isAllDay, calendarID: event.calendarID))
            _reminder = State(initialValue: Store.shared.settings.reminders.own[event.id])
        } else {
            // The next full hour, on the day being looked at.
            let hour = min(calendar.component(.hour, from: .now) + 1, 23)
            let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
            _draft = State(initialValue: EventDraft(start: start, end: start.addingTimeInterval(3600)))
        }
    }

    private var hasTogether: Bool { store.snapshot.calendars.contains { $0.id == HubCalendar.together } }

    var body: some View {
        let locked = event?.lockedReason
        NavigationStack {
            Form {
                if let locked { Section { Label(locked, systemImage: "lock").foregroundStyle(palette.muted) } }
                Group {
                    Section {
                        TextField("Title", text: $draft.title)
                        TextField("Location", text: $draft.location)
                    }
                    Section {
                        Toggle("All day", isOn: $draft.isAllDay)
                        DatePicker("Starts", selection: $draft.start, displayedComponents: draft.isAllDay ? .date : [.date, .hourAndMinute])
                        DatePicker("Ends", selection: $draft.end, in: draft.start..., displayedComponents: draft.isAllDay ? .date : [.date, .hourAndMinute])
                    }
                    if hasTogether && locked == nil {
                        Toggle("Shared", systemImage: "heart.fill", isOn: Binding(
                            get: { draft.calendarID == HubCalendar.together },
                            set: { draft.calendarID = $0 ? HubCalendar.together : HubCalendar.personal }))
                    }
                    Section { TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(3...8) }
                }
                .disabled(locked != nil)
                if let event, !event.isAllDay, !event.isRota {
                    Picker("Reminder", selection: $reminder) {
                        Text("Usual").tag(Int?.none)
                        Text("None").tag(Int?.some(-1))
                        ForEach([0, 10, 30, 60, 120, 1440], id: \.self) { Text(reminderLabel($0)).tag(Int?.some($0)) }
                    }
                    .onChange(of: reminder) { store.settings.reminders.own[event.id] = reminder }
                }
                if let event, !event.isRota, !event.title.isEmpty {
                    Button("Hide all events with this name", systemImage: "eye.slash") {
                        store.settings.hiddenNames = (store.settings.hiddenNames ?? HiddenEvents.usual) + [event.title]
                        dismiss()
                    }
                }
                if event != nil && locked == nil {
                    Button("Delete event", role: .destructive) { confirming = true }
                }
            }
            .onChange(of: draft.start) { old, new in draft.end = draft.end.addingTimeInterval(new.timeIntervalSince(old)) }
            .navigationTitle(event == nil ? "New event" : "Event")
            .navigationBarTitleDisplayMode(.inline)
            .editorBar(canSave: draft.isValid && !busy && locked == nil, showSave: locked == nil) {
                run { await store.save(draft, replacing: event) }
            }
            .confirmationDialog("Delete this event?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let event { run { await store.delete(event) } } }
            }
        }
    }

    private func run(_ work: @escaping () async -> Bool) {
        busy = true
        Task {
            if await work() { dismiss() }
            busy = false
        }
    }
}

func reminderLabel(_ minutes: Int) -> String {
    switch minutes {
    case 0: "At the start"
    case 1440: "1 day before"
    case 60...: minutes == 60 ? "1 hour before" : "\(minutes / 60) hours before"
    default: "\(minutes) min before"
    }
}

struct TaskEditor: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    var task: TaskItem?
    @State private var title: String
    @State private var hasDue: Bool
    @State private var due: Date
    @State private var shared: Bool
    @State private var busy = false
    @State private var confirming = false

    init(task: TaskItem?) {
        self.task = task
        let date = task.flatMap { Day.date($0.due, .current) }
        _title = State(initialValue: task?.title ?? "")
        _hasDue = State(initialValue: date != nil)
        _due = State(initialValue: date ?? .now)
        _shared = State(initialValue: task?.shared ?? false)
    }

    var body: some View {
        let locked = task?.repeating ?? false
        NavigationStack {
            Form {
                if locked { Label("Repeating tasks can't be changed here yet.", systemImage: "lock").foregroundStyle(palette.muted) }
                Group {
                    TextField("Task", text: $title, axis: .vertical)
                    Section {
                        Toggle("Due date", isOn: $hasDue)
                        if hasDue { DatePicker("Due", selection: $due, displayedComponents: .date) }
                    }
                    if store.snapshot.calendars.contains(where: { $0.id == HubCalendar.together }) {
                        Toggle("Shared", systemImage: "heart.fill", isOn: $shared)
                    }
                }
                .disabled(locked)
                if task != nil && !locked {
                    Button("Delete task", role: .destructive) { confirming = true }
                }
            }
            .navigationTitle(task == nil ? "New task" : "Task")
            .navigationBarTitleDisplayMode(.inline)
            .editorBar(canSave: !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 300 && !busy, showSave: !locked) {
                run { await store.save(title: title, due: hasDue ? Day.key(due, .current) : "", shared: shared, replacing: task) }
            }
            .confirmationDialog("Delete this task?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let task { run { await store.delete(task) } } }
            }
        }
    }

    private func run(_ work: @escaping () async -> Bool) {
        busy = true
        Task {
            if await work() { dismiss() }
            busy = false
        }
    }
}

private struct EditorBar: ViewModifier {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    var canSave: Bool
    var showSave: Bool
    var save: () -> Void

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(showSave ? "Cancel" : "Close") { dismiss() } }
                if showSave { ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) } }
            }
            .safeAreaInset(edge: .bottom) {
                if showSave, let problem = store.problem { Text(problem).font(.footnote).foregroundStyle(palette.event).padding() }
            }
    }
}

extension View {
    fileprivate func editorBar(canSave: Bool, showSave: Bool, save: @escaping () -> Void) -> some View {
        modifier(EditorBar(canSave: canSave, showSave: showSave, save: save))
    }
}
