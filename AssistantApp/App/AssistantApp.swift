import AppIntents
import BackgroundTasks
import SwiftUI

/// Carries a tap on Talk, outside the app, to the screen.
@MainActor
final class Router: ObservableObject {
    static let shared = Router()
    @Published var listens = false
}

@main
struct AssistantApp: App {
    private static let refreshID = "com.serrofis.assistant.refresh"
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var assistant = Assistant.shared

    var body: some Scene {
        WindowGroup {
            root
                .environment(\.palette, Palette(assistant.feed?.style ?? .black))
                .preferredColorScheme(.dark)
                .onOpenURL { link in
                    switch link.host() {
                    case "connect": Task { await assistant.connect(Connection(link: link)) }
                    case "talk": if link.lastPathComponent == "listen" { Router.shared.listens = true }
                    default: break
                    }
                }
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active: Task { await assistant.refresh(appears: true) }
            case .background: Self.scheduleRefresh()
            default: break
            }
        }
        .backgroundTask(.appRefresh(Self.refreshID)) {
            await Self.scheduleRefresh()
            await Assistant.shared.refresh()
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "page") {
        case "black": AssistantGallery(style: .black)
        case "red": AssistantGallery(style: .red)
        default: screen
        }
        #else
        screen
        #endif
    }

    @ViewBuilder private var screen: some View {
        if assistant.connection == nil { ConnectView() } else { AssistantView() }
    }

    /// iOS decides when this really runs. The Shortcuts action is the dependable route.
    @MainActor private static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = .now.addingTimeInterval(1800)
        try? BGTaskScheduler.shared.submit(request)
    }
}

struct AssistantShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkToAssistant(), phrases: ["Talk to \(.applicationName)"], shortTitle: "Talk", systemImageName: "mic.fill")
        AppShortcut(intent: RefreshAssistant(), phrases: ["Refresh \(.applicationName)"], shortTitle: "Refresh", systemImageName: "arrow.clockwise")
    }
}
