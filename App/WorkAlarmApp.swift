import AppIntents
import BackgroundTasks
import SwiftUI

@main
struct WorkAlarmApp: App {
    static let refreshID = "com.serrofis.workalarm.refresh"
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onOpenURL { link in Task { await AlarmSync.shared.connect(link) } }
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active: Task { await AlarmSync.shared.sync() }
            case .background: Self.scheduleRefresh()
            default: break
            }
        }
        .backgroundTask(.appRefresh(Self.refreshID)) {
            await Self.scheduleRefresh()
            await AlarmSync.shared.sync()
        }
    }

    /// iOS decides when this really runs. The Shortcuts action below is the dependable route.
    @MainActor static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = .now.addingTimeInterval(3 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}

struct SyncWorkAlarms: AppIntent {
    static let title: LocalizedStringResource = "Sync work alarms"
    static let description = IntentDescription("Reads your shifts and sets the alarms before each one.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await AlarmSync.shared.sync()
        if let message = AlarmSync.shared.errorMessage { return .result(dialog: "\(message)") }
        return .result(dialog: "\(AlarmSync.shared.alarmsSet) work alarms are set.")
    }
}

struct WorkAlarmShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SyncWorkAlarms(), phrases: ["Sync alarms in \(.applicationName)"],
                    shortTitle: "Sync work alarms", systemImageName: "alarm")
    }
}
