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
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    static let shiftDaysAhead = 14

    @Published private(set) var snapshot: Snapshot
    @Published private(set) var problem: String?
    @Published private(set) var syncing = false
    @Published private(set) var connection: Connection?
    /// What changed in the sheet, until it is dismissed.
    @Published var shiftChanges: [String] = []
    @Published var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(settings), forKey: "settings")
            Task { await applyLocally() }
        }
    }

    private(set) var window: Range<Date>
    private let defaults = UserDefaults.standard
    private let calendar = Calendar.current
    private var running: Task<Void, Never>?
    private var demo = false

    private init() {
        var saved = defaults.data(forKey: "settings").flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        saved.skipped = saved.skipped.filter { $0 > .now }
        saved.alarmsOff = saved.alarmsOff.filter { $0 > .now }
        settings = saved
        snapshot = SnapshotStore.load() ?? Snapshot(saved: .distantPast)
        connection = ConnectionStore.load()
        let month = calendar.dateInterval(of: .month, for: .now)!.start
        window = calendar.date(byAdding: .month, value: -1, to: month)!..<calendar.date(byAdding: .month, value: 4, to: month)!
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            demo = true
            snapshot = .demo(now: .now, calendar)
            SnapshotStore.save(snapshot)
        }
        #endif
    }

    // MARK: What the screens show

    var events: [CalendarEvent] {
        Day.withoutDoubles(snapshot.events.filter { !settings.hiddenCalendars.contains($0.calendarID) }, calendar)
    }
    var daysOff: Set<String> { Day.daysOff(snapshot.events, calendar) }
    var nextShift: Shift? { snapshot.nextShift(after: .now) }

    // MARK: Syncing

    func connect(_ link: URL) async {
        guard let new = Connection(link: link), ConnectionStore.save(new) else {
            problem = HubError.badLink.localizedDescription
            return
        }
        connection = new
        await sync()
    }

    /// Syncs run one after another, so two triggers can't set the same alarm twice.
    func sync() async {
        guard !demo else { return }
        await queue { await self.fetchAll() }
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
        var problems: [String] = []
        var next = snapshot

        do {
            let feed = try ShiftFeed.decode(await Hub.send(connection.shifts))
            let shifts = AlarmPlanner.shifts(from: feed)
            let oldEnd = snapshot.saved.addingTimeInterval(TimeInterval(Self.shiftDaysAhead * 86_400))
            let changes = snapshot.saved == .distantPast ? [] :
                AlarmPlanner.differences(from: snapshot.shifts, to: shifts, oldEnd: oldEnd, now: .now, calendar)
            next.shifts = shifts
            next.sheetRead = feed.updated
            next.saved = .now
            if !changes.isEmpty {
                shiftChanges = changes
                await Notifier.shiftsChanged(changes)
            }
        } catch {
            problems.append(error.localizedDescription)
        }

        if connection.opensCalendar {
            do {
                let listed = try await Hub.list(HubCalendar.self, connection.calendars)
                next.take(calendars: listed, now: .now)
                next.events = await fetchEvents(connection, listed, &problems)
                    + snapshot.events.filter { next.missing?[$0.calendarID] != nil }
                next.tasks = try await Hub.list(TaskItem.self, connection.tasks)
                struct Both: Decodable { var both: [String] }
                next.bothOff = try JSONDecoder().decode(Both.self, from: await Hub.send(connection.daysOff(from: window.lowerBound, to: window.upperBound))).both
            } catch {
                problems.append(error.localizedDescription)
            }
        }
        snapshot = next
        await setAlarmsAndReminders(&problems)
        problem = problems.first
    }

    private func fetchEvents(_ connection: Connection, _ calendars: [HubCalendar], _ problems: inout [String]) async -> [CalendarEvent] {
        let window = window
        let results = await withTaskGroup(of: (String, Result<[CalendarEvent], Error>).self) { group in
            for calendar in calendars {
                group.addTask {
                    do {
                        return (calendar.id, .success(try await Hub.events(connection, calendarID: calendar.id, from: window.lowerBound, to: window.upperBound)))
                    } catch {
                        return (calendar.id, .failure(error))
                    }
                }
            }
            var results: [String: Result<[CalendarEvent], Error>] = [:]
            for await (id, result) in group { results[id] = result }
            return results
        }
        var events: [CalendarEvent] = []
        for item in calendars {
            switch results[item.id] {
            case let .success(found): events += found
            case .failure, nil:
                events += snapshot.events.filter { $0.calendarID == item.id }
                problems.append("\(item.name) couldn't be read, so it shows the last copy.")
            }
        }
        return events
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
        snapshot.alarms = AlarmPlanner.alarms(for: snapshot.shifts, leads: settings.leads, skipping: settings.skipped, off: settings.alarmsOff, now: .now)
    }

    private func setAlarmsAndReminders(_ problems: inout [String]) async {
        // Without a good reading of the shifts, the alarms already set are left alone.
        if snapshot.saved != .distantPast {
            plan()
            do {
                let result = try await AlarmSetter.apply(snapshot.alarms)
                snapshot.alarms = result.set
                if let problem = result.problem { problems.insert(problem, at: 0) }
            } catch {
                snapshot.alarms = []
                problems.insert(error.localizedDescription, at: 0)
            }
        }
        await Notifier.apply(ReminderPlanner.plan(events: events, tasks: snapshot.tasks, settings: settings.reminders, now: .now, calendar))
        SnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Changing things

    /// Sends the changes, then reads everything back. Returns whether it worked.
    private func change(_ requests: (Connection) -> [URLRequest]) async -> Bool {
        guard !demo else { return true }
        guard let connection, connection.opensCalendar else {
            problem = HubError.notConnected.localizedDescription
            return false
        }
        do {
            for request in requests(connection) { try await Hub.send(request) }
            await sync()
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
        }
    }

    func delete(_ event: CalendarEvent) async -> Bool {
        await change { [$0.deleteEvent(event)] }
    }

    func save(title: String, due: String, shared: Bool, replacing task: TaskItem?) async -> Bool {
        await change { hub in
            guard let task else { return [hub.addTask(title: title, due: due, shared: shared)] }
            return task.shared ?? false == shared ? [hub.changeTask(task.id, ["title": title, "due": due])]
                : [hub.addTask(title: title, due: due, done: task.done, shared: shared), hub.deleteTask(task.id)]
        }
    }

    func delete(_ task: TaskItem) async -> Bool {
        await change { [$0.deleteTask(task.id)] }
    }

    func toggle(taskID: String) async {
        guard let index = snapshot.tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let done = !snapshot.tasks[index].done
        snapshot.tasks[index].done = done   // Shown at once; the sync after it puts it right if the box refuses.
        SnapshotStore.save(snapshot)
        _ = await change { [$0.changeTask(taskID, ["done": done])] }
    }
}
