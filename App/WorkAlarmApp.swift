import AppIntents
import BackgroundTasks
import SwiftUI

@main
struct WorkAlarmApp: App {
    static let refreshID = "com.serrofis.workalarm.refresh"
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            root
                .preferredColorScheme(.dark)
                .onOpenURL { link in
                    if link.host() == "connect" { Task { await Store.shared.connect(link) } }
                    if link.host() == "assistant" { Router.shared.part = link.lastPathComponent == "dictate" ? .dictate : .assistant }
                    if let address = FrontPage.Headline.address(in: link) { UIApplication.shared.open(address) }
                }
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active:
                Task { await Store.shared.syncIfOld() }
                #if DEBUG
                let seconds = UserDefaults.standard.double(forKey: "timer")   // For the UI test.
                if seconds > 0 && !Timers.shared.running.contains(where: { $0.name == "Test timer" }) { Task { try? await Timers.shared.start("Test timer", seconds: seconds) } }
                #endif
            case .background: Self.scheduleRefresh()
            default: break
            }
        }
        .backgroundTask(.appRefresh(Self.refreshID)) {
            await Self.scheduleRefresh()
            await Store.shared.sync()
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "tab") {
        case "widgets": WidgetGallery(page: 1)
        case "lock": LockGallery()
        case "cards": CardGallery(together: false)
        case "boards": CardGallery(together: true)
        case "widgets2": WidgetGallery(page: 2)
        case "assistantBlack": AssistantGallery(style: .black)
        case "assistantRed": AssistantGallery(style: .red)
        case "front": WidgetSourceGallery(page: 3)
        case "widgetSource": WidgetSourceGallery()
        default: RootView()
        }
        #else
        RootView()
        #endif
    }

    /// iOS decides when this really runs. The Shortcuts action below is the dependable route.
    @MainActor static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = .now.addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// A LiveActivityIntent, because only those may add live cards while the app is closed.
struct SyncWorkAlarms: LiveActivityIntent {
    static let title: LocalizedStringResource = "Sync work alarms"
    static let description = IntentDescription("Reads your shifts and calendar, and sets the alarms before each shift.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await Store.shared.sync()
        if let problem = Store.shared.problem { return .result(dialog: "\(problem)") }
        return .result(dialog: "\(Store.shared.snapshot.alarms.count) work alarms are set.")
    }
}

/// Runs when a work alarm is stopped. iOS stops the alarm itself; this takes away the finished cards and adds the next ones.
struct AlarmStopped: LiveActivityIntent {
    static let title: LocalizedStringResource = "Alarm stopped"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await Store.shared.sync()
        return .result()
    }
}

struct WorkAlarmShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SyncWorkAlarms(), phrases: ["Sync alarms in \(.applicationName)"],
                    shortTitle: "Sync work alarms", systemImageName: "alarm")
        AppShortcut(intent: RefreshAssistant(), phrases: ["Refresh the assistant in \(.applicationName)"],
                    shortTitle: "Refresh the assistant", systemImageName: "arrow.clockwise")
    }
}
