import ActivityKit
import AlarmKit
import Security
import SwiftUI

struct WorkAlarmMetadata: AlarmMetadata {}

enum SyncError: LocalizedError {
    case notConnected, alarmAccess, refused, server(Int), badLink, partial(set: Int, wanted: Int, reason: String)

    var errorDescription: String? {
        switch self {
        case .notConnected: "Open the suite's calendar on this iPhone and tap Connect alarm app in its settings."
        case .alarmAccess: "Allow alarms for this app in Settings. Without that, nothing will ring."
        case .refused: "The box no longer accepts this app. Connect it again from the calendar's settings."
        case let .server(status): "The box answered with error \(status). Alarms already set will still ring."
        case .badLink: "That connect link isn't valid. Make a new one in the calendar's settings."
        case let .partial(set, wanted, reason): "Only \(set) of \(wanted) alarms could be set. \(reason)"
        }
    }
}

/// The connection holds a token, so it lives in the keychain. It can be read
/// after the first unlock, because syncs also run while the iPhone is locked.
enum ConnectionStore {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "com.serrofis.workalarm", kSecAttrAccount: "connection",
    ]

    static func load() -> Connection? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Connection.self, from: data)
    }

    static func save(_ connection: Connection) -> Bool {
        guard let data = try? JSONEncoder().encode(connection) else { return false }
        SecItemDelete(query as CFDictionary)
        let item = query.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

/// Reads shifts from the box and keeps the system alarms matched to them.
@MainActor
final class AlarmSync: ObservableObject {
    static let shared = AlarmSync()

    @Published private(set) var shifts: [Shift] = []
    @Published private(set) var alarmsSet = 0
    @Published private(set) var lastSync: Date?
    @Published private(set) var sheetRead: Date?
    @Published private(set) var errorMessage: String?

    @Published private(set) var skipped: Set<Date> {
        didSet { defaults.set(skipped.map(\.timeIntervalSince1970), forKey: "skipped") }
    }

    private let defaults = UserDefaults.standard
    private let manager = AlarmManager.shared
    private var running: Task<Void, Never>?

    private init() {
        let times = defaults.array(forKey: "skipped") as? [Double] ?? []
        skipped = Set(times.map(Date.init(timeIntervalSince1970:)))
        lastSync = defaults.object(forKey: "lastSync") as? Date
    }

    func connect(_ link: URL) async {
        guard let connection = Connection(link: link), ConnectionStore.save(connection) else {
            errorMessage = SyncError.badLink.localizedDescription
            return
        }
        await sync()
    }

    func setSkipped(_ shift: Shift, _ skip: Bool) {
        if skip { skipped.insert(shift.start) } else { skipped.remove(shift.start) }
    }

    /// Syncs run one after another, so two triggers can't set the same alarm twice.
    func sync() async {
        let previous = running
        let task = Task {
            await previous?.value
            await self.runOnce()
        }
        running = task
        await task.value
    }

    private func runOnce() async {
        do {
            try await update()
            errorMessage = nil
            lastSync = .now
            defaults.set(lastSync, forKey: "lastSync")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Any failure here leaves the alarms already set alone.
    private func update() async throws {
        guard let connection = ConnectionStore.load() else { throw SyncError.notConnected }
        let (data, response) = try await URLSession.shared.data(for: connection.request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw SyncError.refused }
        guard status == 200 else { throw SyncError.server(status) }
        let feed = try ShiftFeed.decode(data)

        let now = Date.now
        let all = AlarmPlanner.shifts(from: feed)
        shifts = all.filter { $0.start > now }
        sheetRead = feed.updated
        skipped = skipped.filter { $0 > now }
        try await apply(AlarmPlanner.alarms(for: all, skipping: skipped, now: now))
    }

    private func apply(_ wanted: [PlannedAlarm]) async throws {
        guard try await manager.requestAuthorization() == .authorized else { throw SyncError.alarmAccess }

        let current = try manager.alarms
        // An alarm that is ringing right now is no longer "wanted", but must not be silenced.
        let ringing = Set(current.filter { $0.state == .alerting }.map(\.id))
        let changes = AlarmPlanner.changes(existing: Set(current.map(\.id)), wanted: wanted)
        for id in changes.cancel.subtracting(ringing) { try? manager.cancel(id: id) }

        var failure: Error?
        for alarm in changes.add {
            do {
                _ = try await manager.schedule(id: alarm.id, configuration: configuration(for: alarm))
            } catch {
                failure = error   // Soonest alarms go first, so those are the ones that get set.
                break
            }
        }

        let wantedIDs = Set(wanted.map(\.id))
        alarmsSet = try manager.alarms.filter { wantedIDs.contains($0.id) }.count
        if let failure {
            throw SyncError.partial(set: alarmsSet, wanted: wanted.count, reason: failure.localizedDescription)
        }
    }

    private func configuration(for alarm: PlannedAlarm) -> AlarmManager.AlarmConfiguration<WorkAlarmMetadata> {
        let title: LocalizedStringResource = "Work in \(alarm.minutesBefore) minutes"
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title, secondaryButton: nil, secondaryButtonBehavior: nil)
        } else {
            alert = AlarmPresentation.Alert(
                title: title,
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
                secondaryButton: nil, secondaryButtonBehavior: nil)
        }
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                                         metadata: WorkAlarmMetadata(), tintColor: Color.orange)
        return AlarmManager.AlarmConfiguration(
            countdownDuration: nil, schedule: .fixed(alarm.fireDate), attributes: attributes,
            stopIntent: nil, secondaryIntent: nil, sound: .default)
    }
}
