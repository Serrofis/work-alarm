import Foundation
import WidgetKit

/// Where the widgets get their data: the app's copy when the install lets them share a folder,
/// and otherwise straight from the hub, with a key from the app.
actor WidgetSource {
    static let shared = WidgetSource()
    static let help = "Copy the widget key in the app's settings, then paste it into a Day dial widget with Edit Widget."

    struct Reading {
        var snapshot: Snapshot?
        var problem: String?
        /// The widget has to come back for news itself, because the app can't hand it over.
        var readsHub = false
    }

    private var running: Task<Reading, Never>?

    func read(pasted: String? = nil) async -> Reading {
        if SnapshotStore.sharedFolder != nil {
            return Reading(snapshot: SnapshotStore.load()?.withoutHidden(), problem: "Open Work Alarm once")
        }
        if let pasted, !pasted.isEmpty {
            guard let access = WidgetAccess(code: pasted) else { return Reading(problem: "That key isn't complete. " + Self.help) }
            if access != Keychain.load(WidgetAccess.self, .pastedKey), Keychain.save(access, .pastedKey) {
                WidgetCenter.shared.reloadAllTimelines()   // The other widgets can use it too.
            }
        }
        guard let access = Keychain.load(WidgetAccess.self, .widgetKey) ?? Keychain.load(WidgetAccess.self, .pastedKey) else {
            return Reading(problem: Self.help)
        }
        // All widgets reload together, so they share one reading.
        if let running { return await running.value }
        let task = Task { await Self.fetch(access) }
        running = task
        let reading = await task.value
        running = nil
        return reading
    }

    private static func fetch(_ access: WidgetAccess) async -> Reading {
        let old = SnapshotStore.load(.widgets)
        if let old, abs(old.saved.timeIntervalSinceNow) < 5 { return Reading(snapshot: old.withoutHidden(), readsHub: true) }
        let calendar = Calendar.current
        let month = calendar.dateInterval(of: .month, for: .now)!
        let window = month.start..<calendar.date(byAdding: .day, value: 15, to: month.end)!
        var (next, problems) = await Hub.read(access.connection, window, after: old ?? Snapshot(saved: .distantPast))
        guard next.saved != .distantPast else { return Reading(problem: problems.first, readsHub: true) }
        next.hidden = access.hidden
        next.hiddenNames = access.hiddenNames
        next.theme = access.theme
        next.hidesNames = access.hidesNames
        next.alarms = AlarmPlanner.alarms(for: next.shifts, leads: access.leads, skipping: access.skipped, off: access.alarmsOff, now: .now)
        SnapshotStore.save(next, .widgets)
        return Reading(snapshot: next.withoutHidden(), readsHub: true)
    }
}
