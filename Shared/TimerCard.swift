import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

nonisolated struct TimerMetadata: AlarmMetadata {
    var name: String
}

/// The card of a running timer. iOS adds and removes it, together with the timer.
struct TimerCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<TimerMetadata>.self) { context in
            TimerCardView(name: context.attributes.metadata?.name ?? "Timer", id: context.state.alarmID, countdown: context.state.countdown)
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

    var body: some View {
        let colors = CardColors.timer
        HStack(spacing: 13) {
            CardIconView(icon: .timer(name), size: 36)
                .foregroundStyle(colors.accent)
                .frame(width: 72, height: 72)
                .overlay {
                    if let countdown {
                        ProgressView(timerInterval: countdown.range, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                            .progressViewStyle(.circular).tint(colors.accent)
                    }
                }
            VStack(alignment: .leading, spacing: 0) {
                if let countdown {
                    Text("\(name), rings \(countdown.fireDate.clock)").font(.manrope(14)).foregroundStyle(colors.muted)
                    CardCountdown(range: countdown.range, color: colors.accent)
                } else {
                    Text(name).font(.manrope(14)).foregroundStyle(colors.muted)
                    Text("Time's up").font(.manrope(26, .bold)).foregroundStyle(colors.accent)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 7) {
                if let countdown {
                    Button(intent: AddFiveMinutes(id: id, name: name, rings: countdown.fireDate)) { round(colors.track) { Text("+5").font(.manrope(15, .bold)) } }
                        .accessibilityLabel("+5 min")
                }
                Button(intent: StopTimer(id: id)) { round(colors.accent) { Image(systemName: "stop.fill").foregroundStyle(.black) } }
                    .accessibilityLabel("Stop")
            }
            .buttonStyle(.plain)
        }
        .card(colors)
    }

    private func round(_ color: Color, @ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: 44, height: 44).background(color, in: .circle)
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
