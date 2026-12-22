import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

nonisolated struct TimerMetadata: AlarmMetadata {
    var name: String
    var theme: Theme?
}

/// The card of a running timer. iOS adds and removes it, together with the timer.
struct TimerCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<TimerMetadata>.self) { context in
            let palette = (context.attributes.metadata?.theme ?? .forest).palette
            TimerCardView(name: context.attributes.metadata?.name ?? "Timer", id: context.state.alarmID, countdown: context.state.countdown, palette: palette)
                .activityBackgroundTint(palette.background)
                .activitySystemActionForegroundColor(palette.text)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text(context.attributes.metadata?.name ?? "Timer").lineLimit(1) }
                DynamicIslandExpandedRegion(.bottom) {
                    if let countdown = context.state.countdown { Text(timerInterval: countdown.range, countsDown: true).font(.title.bold()) }
                }
            } compactLeading: {
                Image(systemName: "timer")
            } compactTrailing: {
                if let countdown = context.state.countdown { Text(countdown.fireDate.clock) }
            } minimal: {
                Image(systemName: "timer")
            }
        }
    }
}

extension AlarmPresentationState {
    var countdown: Mode.Countdown? {
        if case let .countdown(countdown) = mode { countdown } else { nil }
    }
}

extension AlarmPresentationState.Mode.Countdown {
    var range: ClosedRange<Date> { min(startDate.addingTimeInterval(-previouslyElapsedDuration), fireDate)...fireDate }
}

struct TimerCardView: View {
    var name: String
    var id: UUID
    var countdown: AlarmPresentationState.Mode.Countdown?
    var palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name).lineLimit(1)
                Spacer(minLength: 12)
                if let countdown { Text("Rings at \(countdown.fireDate.clock)").fixedSize() }
            }
            .font(.manrope(14)).foregroundStyle(palette.muted)
            HStack(spacing: 8) {
                if let countdown {
                    Text(timerInterval: countdown.range, countsDown: true)
                        .font(.manrope(34, .bold)).monospacedDigit().foregroundStyle(palette.accent)
                        .frame(maxWidth: 150, alignment: .leading)
                    Spacer(minLength: 0)
                    Button(intent: AddFiveMinutes(id: id, name: name, rings: countdown.fireDate)) { pill("+5 min", palette.text, palette.track) }
                } else {
                    Text("Time's up").font(.manrope(28, .bold)).foregroundStyle(palette.accent)
                    Spacer(minLength: 0)
                }
                Button(intent: StopTimer(id: id)) { pill("Stop", palette.background, palette.accent) }
            }
            .buttonStyle(.plain)
            if let countdown {
                ProgressView(timerInterval: countdown.range, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                    .progressViewStyle(.linear).tint(palette.accent)
            }
        }
        .foregroundStyle(palette.text)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(palette.backdrop)
    }

    private func pill(_ text: String, _ color: Color, _ background: Color) -> some View {
        Text(text).font(.manrope(14, .bold)).foregroundStyle(color).padding(.horizontal, 14).padding(.vertical, 9).background(background, in: .capsule).fixedSize()
    }
}

// MARK: What the buttons do. All of it runs inside the app.

struct StartTimer: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start a timer"
    static let description = IntentDescription("Starts a timer that shows on the Lock Screen and rings like an alarm.")

    @Parameter(title: "Name", default: "Laundry") var name: String
    @Parameter(title: "Minutes", default: 60, inclusiveRange: (1, 1440)) var minutes: Int

    init() {}
    init(name: String, minutes: Int) {
        self.name = name
        self.minutes = minutes
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        try await Timers.shared.start(name, seconds: TimeInterval(minutes * 60))
        #endif
        return .result()
    }
}

struct AddFiveMinutes: LiveActivityIntent {
    static let title: LocalizedStringResource = "Add five minutes"
    static let isDiscoverable = false

    @Parameter(title: "Timer") var id: String
    @Parameter(title: "Name") var name: String
    @Parameter(title: "Rings") var rings: Date

    init() {}
    init(id: UUID, name: String, rings: Date) {
        self.id = id.uuidString
        self.name = name
        self.rings = rings
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        // The new one is set first, so a failure can't lose the timer.
        try await Timers.shared.start(name, seconds: max(0, rings.timeIntervalSinceNow) + 300)
        if let id = UUID(uuidString: id) { Timers.shared.stop(id) }
        #endif
        return .result()
    }
}

struct StopTimer: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop the timer"
    static let isDiscoverable = false

    @Parameter(title: "Timer") var id: String

    init() {}
    init(id: UUID) { self.id = id.uuidString }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        if let id = UUID(uuidString: id) { Timers.shared.stop(id) }
        #endif
        return .result()
    }
}

/// A corner button or Control Center button for one timer.
struct TimerControlOptions: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Timer"
    @Parameter(title: "Name", default: "Laundry") var name: String
    @Parameter(title: "Minutes", default: 60, inclusiveRange: (1, 1440)) var minutes: Int
}

struct TimerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "timer", intent: TimerControlOptions.self) { options in
            ControlWidgetButton(action: StartTimer(name: options.name, minutes: options.minutes)) { Label("\(options.name), \(options.minutes) min", systemImage: "timer") }
        }
        .displayName("Start a timer")
        .description("Laundry for an hour, or anything else you set.")
    }
}
