import SwiftUI
import WidgetKit

struct Settings: Codable, Equatable {
    var hiddenCalendars: Set<String> = []
    var leads = AlarmPlanner.usualLeads
    /// Starts of shifts that shouldn't ring at all.
    var skipped: Set<Date> = []
    /// Times of single alarms that are switched off.
    var alarmsOff: Set<Date> = []
    var reminders = ReminderSettings()
    /// Optional, so that settings saved before there was a choice still load.
    var theme: Theme?
    /// Live cards on the Lock Screen. Nil counts as on.
    var liveCards: Bool?
    var hidesNames: Bool?
    /// Hours of sleep before work, for the wind-down card. Nil counts as eight, and 0 is no card.
    var sleepHours: Double?
    /// Names of events to leave out everywhere. Nil is the usual ones.
    var hiddenNames: [String]?
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    static let shiftDaysAhead = 14

    @Published private(set) var snapshot: Snapshot {
        didSet { if snapshot.events != oldValue.events { sortOutEvents() } }
    }
    /// The events to show. Worked out once per change, because the screens read them many times.
    private(set) var events: [CalendarEvent] = []
    private(set) var daysOff: Set<String> = []
    @Published private(set) var problem: String?
    @Published private(set) var syncing = false
    @Published private(set) var connection: Connection?
    /// What changed in the sheet, until it is dismissed.
    @Published var shiftChanges: [String] = []
    @Published var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            if settings.hiddenCalendars != oldValue.hiddenCalendars || settings.hiddenNames != oldValue.hiddenNames { sortOutEvents() }
            defaults.set(try? JSONEncoder().encode(settings), forKey: "settings")
            Task { await applyLocally() }
        }
    }

    private(set) var window: Range<Date>
    private let defaults = UserDefaults.standard
    private let calendar = Calendar.current
    private var running: Task<Void, Never>?
    private var demo = false
    private var lastSync: Date?
    /// What the widgets were last told to show.
    private var toldWidgets: Snapshot?

    private init() {
        var saved = defaults.data(forKey: "settings").flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        saved.skipped = saved.skipped.filter { $0 > .now }
        saved.alarmsOff = saved.alarmsOff.filter { $0 > .now }
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "theme") { saved.theme = Theme(rawValue: name) }   // For screenshots.
        #endif
        settings = saved
        snapshot = SnapshotStore.load() ?? Snapshot(saved: .distantPast)
        connection = Keychain.load(Connection.self, .connection)
        let month = calendar.dateInterval(of: .month, for: .now)!.start
        window = calendar.date(byAdding: .month, value: -1, to: month)!..<calendar.date(byAdding: .month, value: 4, to: month)!
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            demo = true
            snapshot = .demo(now: .now, calendar)
            SnapshotStore.save(snapshot)
        }
        #endif
        sortOutEvents()
    }

    // MARK: What the screens show

    private func sortOutEvents() {
        events = Day.withoutDoubles(snapshot.events.shown(hiding: settings.hiddenCalendars, names: settings.hiddenNames), calendar)
        daysOff = Day.daysOff(snapshot.events, calendar)
    }
    var nextShift: Shift? { snapshot.nextShift(after: .now) }

    var widgetAccess: WidgetAccess? {
        connection.map {
            WidgetAccess(connection: $0, hidden: settings.hiddenCalendars, leads: settings.leads, skipped: settings.skipped, alarmsOff: settings.alarmsOff, theme: settings.theme, hidesNames: settings.hidesNames,
                         hiddenNames: settings.hiddenNames)
        }
    }

    // MARK: Syncing

    func connect(_ link: URL) async {
        guard let new = Connection(link: link), Keychain.save(new, .connection) else {
            problem = HubError.badLink.localizedDescription
            return
        }
        connection = new
        await sync()
    }

    /// Syncs run one after another, so two triggers can't set the same alarm twice.
    func sync() async {
        guard !demo else { return }
        let assistant = Task { await Assistant.shared.refresh() }   // At the same time, and never in the way of the alarms.
        await queue { await self.fetchAll() }
        await assistant.value   // Or iOS may stop the app before he answered.
    }

    /// When the app comes to the front, which also happens after a glance at something else.
    func syncIfOld() async {
        if problem == nil, let lastSync, abs(lastSync.timeIntervalSinceNow) < 30 { return }
        await sync()
    }

    /// Makes sure a month is loaded before it is shown.
    func show(month: Date) async {
        let start = calendar.dateInterval(of: .month, for: month)!.start
        let end = calendar.date(byAdding: .month, value: 1, to: start)!
        guard start < window.lowerBound || end > window.upperBound else { return }
        window = min(start, window.lowerBound)..<max(end, window.upperBound)
        await sync()
    }

    private func queue(_ work: @escaping @MainActor () async -> Void) async {
        let previous = running
        let task = Task {
            await previous?.value
            await work()
        }
        running = task
        await task.value
    }

    /// Whatever can't be read keeps its last good copy, and alarms already set stay set.
    private func fetchAll() async {
        guard let connection else {
            problem = HubError.notConnected.localizedDescription
            return
        }
        syncing = true
        defer { syncing = false }
        let old = snapshot
        var (next, problems) = await Hub.read(connection, window, after: old)
        next.tasks = snapshot.tasks == old.tasks ? next.tasks : snapshot.tasks   // Ticked while reading; the sync after it settles it.
        if next.saved != old.saved, old.saved != .distantPast {
            let oldEnd = old.saved.addingTimeInterval(TimeInterval(Self.shiftDaysAhead * 86_400))
            let changes = AlarmPlanner.differences(from: old.shifts, to: next.shifts, oldEnd: oldEnd, now: .now, calendar)
            if !changes.isEmpty {
                shiftChanges = changes
                await Notifier.shiftsChanged(changes)
            }
        }
        snapshot = next
        await setAlarmsAndReminders(&problems)
        problem = problems.first
        lastSync = .now
    }

    /// After a change to the settings, which needs nothing from the box.
    private func applyLocally() async {
        guard !demo else {
            plan()
            return
        }
        await queue {
            var problems: [String] = []
            await self.setAlarmsAndReminders(&problems)
            if let first = problems.first { self.problem = first }
        }
    }

    private func plan() {
        take(\.alarms, AlarmPlanner.alarms(for: snapshot.shifts, leads: settings.leads, skipping: settings.skipped, off: settings.alarmsOff, now: .now))
    }

    /// Every write to the snapshot redraws the screens, so only real changes are written.
    private func take<Value: Equatable>(_ part: WritableKeyPath<Snapshot, Value>, _ value: Value) {
        if snapshot[keyPath: part] != value { snapshot[keyPath: part] = value }
    }

    var cards: [EventCard] {
        guard settings.liveCards ?? true else { return [] }
        let rain = snapshot.front?.fresh(at: .now, calendar).weather?.rainFrom.flatMap(Day.instant)
        return CardPlanner.plan(events: snapshot.events.shown(hiding: settings.hiddenCalendars, names: settings.hiddenNames), shifts: snapshot.shifts,
                                leads: settings.leads, skipped: settings.skipped, alarmsOff: settings.alarmsOff,
                                sleepHours: settings.sleepHours == 0 ? nil : settings.sleepHours ?? 8, hidesNames: settings.hidesNames ?? false,
                                rainFrom: rain, now: .now, calendar)
    }

    private func setAlarmsAndReminders(_ problems: inout [String]) async {
        // Without a good reading of the shifts, the alarms already set are left alone.
        if snapshot.saved != .distantPast {
            plan()
            do {
                let result = try await AlarmSetter.apply(snapshot.alarms, tint: (settings.theme ?? .forest).palette.accentDeep)
                take(\.alarms, result.set)
                if let problem = result.problem { problems.insert(problem, at: 0) }
            } catch {
                take(\.alarms, [])
                problems.insert(error.localizedDescription, at: 0)
            }
        }
        await Notifier.apply(ReminderPlanner.plan(events: events, tasks: snapshot.tasks, settings: settings.reminders, now: .now, calendar))
        take(\.hidden, settings.hiddenCalendars)
        take(\.hiddenNames, settings.hiddenNames)
        take(\.theme, settings.theme)
        take(\.hidesNames, settings.hidesNames)
        if let problem = await Boards.shared.update() { problems.append(problem) }
        keep()
        if let widgetAccess, widgetAccess != Keychain.load(WidgetAccess.self, .widgetKey) { _ = Keychain.save(widgetAccess, .widgetKey) }
        tellWidgets()
    }

    private func keep() { SnapshotStore.saveSoon(snapshot) }

    /// Redrawing all widgets is slow, so only when they would look different.
    private func tellWidgets() {
        if let toldWidgets, toldWidgets.looksLike(snapshot) { return }
        toldWidgets = snapshot
        WidgetCenter.shared.reloadAllTimelines()
    }

    func show(_ error: Error) { problem = error.localizedDescription }

    // MARK: Changing things

    /// Sends the changes and shows them. Reading everything back happens after that, without anyone waiting for it.
    private func change(_ requests: (Connection) -> [URLRequest], show: (inout Snapshot) -> Void = { _ in }) async -> Bool {
        guard !demo else { return true }
        guard let connection, connection.opensCalendar else {
            problem = HubError.notConnected.localizedDescription
            return false
        }
        do {
            for request in requests(connection) { try await Hub.send(request) }
            var changed = snapshot
            show(&changed)
            if changed != snapshot { snapshot = changed }
            Task { await sync() }
            return true
        } catch {
            await sync()
            problem = error.localizedDescription
            return false
        }
    }

    func save(_ draft: EventDraft, replacing event: CalendarEvent?) async -> Bool {
        await change { hub in
            guard let event else { return [hub.addEvent(draft, calendar)] }
            // Between calendars, the copy is made before the original goes, so a failure can't lose the event.
            return event.calendarID == draft.calendarID ? [hub.changeEvent(event, to: draft, calendar)]
                : [hub.addEvent(draft, calendar), hub.deleteEvent(event)]
        } show: { snapshot in
            snapshot.events.removeAll { $0.id == event?.id }
            snapshot.events.append(draft.event(id: event?.eventID ?? UUID().uuidString, calendar))
        }
    }

    func delete(_ event: CalendarEvent) async -> Bool {
        await change { [$0.deleteEvent(event)] } show: { $0.events.removeAll { $0.id == event.id } }
    }

    func save(title: String, due: String, shared: Bool, replacing task: TaskItem?) async -> Bool {
        await change { hub in
            guard let task else { return [hub.addTask(title: title, due: due, shared: shared)] }
            return task.shared ?? false == shared ? [hub.changeTask(task.id, ["title": title, "due": due])]
                : [hub.addTask(title: title, due: due, done: task.done, shared: shared), hub.deleteTask(task.id)]
        } show: { snapshot in
            snapshot.tasks.removeAll { $0.id == task?.id }
            snapshot.tasks.append(TaskItem(id: task?.id ?? UUID().uuidString, title: title, due: due, done: task?.done ?? false, shared: shared, repeating: task?.repeating))
        }
    }

    func delete(_ task: TaskItem) async -> Bool {
        await change { [$0.deleteTask(task.id)] } show: { $0.tasks.removeAll { $0.id == task.id } }
    }

    func toggle(taskID: String) async {
        // A widget can know a task before the app does.
        if !snapshot.tasks.contains(where: { $0.id == taskID }) { await sync() }
        guard let index = snapshot.tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let done = !snapshot.tasks[index].done
        snapshot.tasks[index].done = done   // Shown at once; the sync after it puts it right if the box refuses.
        keep()
        await Boards.shared.update()
        if await change({ [$0.changeTask(taskID, ["done": done])] }) { tellWidgets() }
    }
}
