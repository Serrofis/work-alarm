import SwiftUI
import UniformTypeIdentifiers

struct SearchView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @Binding var day: Date
    @Binding var tab: AppTab
    @State private var text = ""

    private func matches(_ parts: String...) -> Bool {
        parts.contains { $0.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    var body: some View {
        NavigationStack {
            List {
                if !text.isEmpty {
                    let events = store.events.filter { matches($0.title, $0.location, $0.notes) }.sorted { $0.start < $1.start }
                    let tasks = TaskItem.ordered(store.snapshot.tasks.filter { matches($0.title) })
                    Section("Events") {
                        ForEach(events) { event in
                            Button {
                                day = Calendar.current.startOfDay(for: event.start)
                                tab = .day
                                dismiss()
                            } label: {
                                LabeledContent(event.displayTitle, value: event.start.formatted(.dateTime.weekday(.abbreviated).day().month()))
                            }
                        }
                        if events.isEmpty { Text("No matches").foregroundStyle(palette.muted) }
                    }
                    Section("Tasks") {
                        ForEach(tasks) { LabeledContent($0.title, value: $0.done ? "Done" : Day.dueLabel($0.due, now: .now, .current)) }
                        if tasks.isEmpty { Text("No matches").foregroundStyle(palette.muted) }
                    }
                } else {
                    let end = store.window.upperBound.addingTimeInterval(-1)
                    Text("Searches tasks, and events from \(store.window.lowerBound.formatted(.dateTime.month(.wide).year())) to \(end.formatted(.dateTime.month(.wide).year())).").foregroundStyle(palette.muted)
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Events and tasks")
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

struct SettingsView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var newName = ""

    private var hiddenNames: [String] { store.settings.hiddenNames ?? HiddenEvents.usual }

    private func hideNew() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, !hiddenNames.contains(name) { store.settings.hiddenNames = hiddenNames + [name] }
        newName = ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Colours", selection: Binding(get: { store.settings.theme ?? .forest }, set: { store.settings.theme = $0 })) {
                        Section("Dark") { ForEach(Theme.dark, content: themeRow) }
                        Section("Softer") { ForEach(Theme.softer, content: themeRow) }
                    }
                    .pickerStyle(.navigationLink)
                } footer: {
                    Text("Widgets follow this when they can. To choose for one widget, hold it and tap Edit Widget.")
                }
                Section("Calendars") {
                    ForEach(store.snapshot.calendars) { calendar in
                        Toggle(calendar.name, isOn: Binding(
                            get: { !store.settings.hiddenCalendars.contains(calendar.id) },
                            set: { on in
                                if on { store.settings.hiddenCalendars.remove(calendar.id) } else { store.settings.hiddenCalendars.insert(calendar.id) }
                            }))
                    }
                    if store.snapshot.calendars.isEmpty { Text("Not connected yet").foregroundStyle(palette.muted) }
                }
                Section {
                    ForEach(hiddenNames, id: \.self) { name in
                        LabeledContent(name) {
                            Button("Show \(name) again", systemImage: "minus.circle") { store.settings.hiddenNames = hiddenNames.filter { $0 != name } }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                    TextField("Add a name", text: $newName).submitLabel(.done).onSubmit(hideNew)
                } header: {
                    Text("Hidden events")
                } footer: {
                    Text("Events with all these words in their name don't show in the calendar, on the live card or in widgets, and don't remind you. They stay in your calendar.")
                }
                Section {
                    Picker("Before events", selection: $store.settings.reminders.eventMinutes) {
                        Text("None").tag(Int?.none)
                        ForEach([0, 10, 30, 60, 120, 1440], id: \.self) { Text(reminderLabel($0)).tag(Int?.some($0)) }
                    }
                    Toggle("Tasks at 09:00 when due", isOn: $store.settings.reminders.tasks)
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("Shifts have alarms instead. Open an event to give it its own reminder.")
                }
                Section {
                    Toggle("Events on the live card", isOn: Binding(get: { store.settings.liveCards ?? true }, set: { store.settings.liveCards = $0 }))
                    if store.settings.liveCards ?? true {
                        Picker("Wind down before work", selection: Binding(get: { store.settings.sleepHours ?? 8 }, set: { store.settings.sleepHours = $0 })) {
                            Text("Off").tag(0.0)
                            ForEach([6, 6.5, 7, 7.5, 8, 8.5, 9], id: \.self) { Text("\($0.formatted()) h of sleep").tag($0) }
                        }
                    }
                    Toggle("Hide names", isOn: Binding(get: { store.settings.hidesNames ?? false }, set: { store.settings.hidesNames = $0 }))
                } header: {
                    Text("Lock Screen")
                } footer: {
                    Text("There is one live card, because iPhone piles up several from the same app. It counts down to work from the first alarm, to other events from an hour before, and to bedtime. Timers and pinned lists join it, and so does what comes later that day. Hide names leaves out what events are called, there and in Lock Screen widgets. Tasks you pin still show.")
                }
                Section {
                    if let connection = store.connection {
                        Link("Open the web calendar", destination: connection.base.appending(path: "calendar"))
                    }
                    if let read = store.snapshot.sheetRead { LabeledContent("Shifts sheet read", value: read.formatted(date: .abbreviated, time: .shortened)) }
                    Button(store.syncing ? "Syncing…" : "Sync now") { Task { await store.sync() } }.disabled(store.syncing)
                } header: {
                    Text("Connection")
                } footer: {
                    Text("Add Google accounts, subscribe to calendars and import files in the web calendar.")
                }
                if SnapshotStore.sharedFolder == nil, let access = store.widgetAccess {
                    Section {
                        Button(copied ? "Copied" : "Copy widget key", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.setItems([[UTType.plainText.identifier: access.code]],
                                                          options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(600)])
                            copied = true
                        }
                    } header: {
                        Text("Widgets")
                    } footer: {
                        Text("If your widgets ask for a key, copy it here. Add a Day dial widget, hold it, tap Edit Widget and paste the key. The other widgets then use it too. It opens your calendar, so don't share it.")
                    }
                }
            }
            .navigationTitle("Calendars and settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private func themeRow(_ theme: Theme) -> some View {
    HStack {
        Text(theme.name)
        Spacer()
        Swatch(palette: theme.palette)
    }
}

private struct Swatch: View {
    var palette: Palette

    var body: some View {
        HStack(spacing: 0) {
            palette.background
            palette.accent
            palette.accentDeep
            palette.event
        }
        .frame(width: 72, height: 22)
        .clipShape(.capsule)
        .overlay { Capsule().strokeBorder(.white.opacity(0.25)) }
        .accessibilityHidden(true)
    }
}
