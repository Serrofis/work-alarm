import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

nonisolated struct TimerMetadata: AlarmMetadata {}

/// A timer that has the whole card.
struct TimerCardView: View {
    var timer: BoardTimer
    var now: Date

    var body: some View {
        let colors = CardColors.timer, range = timer.started...max(timer.rings, timer.started)
        HStack(spacing: 13) {
            CardIconView(icon: .timer(timer.name), size: 36)
                .foregroundStyle(colors.accent)
                .frame(width: 72, height: 72)
                .overlay {
                    ProgressView(timerInterval: range, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .progressViewStyle(.circular).tint(colors.accent)
                }
            TimerText(timer: timer, now: now, size: 34)
            TimerButtons(timer: timer, now: now, size: 44)
        }
        .card(colors)
    }
}

/// A timer that shares the card.
struct TimerBlock: View {
    var timer: BoardTimer
    var now: Date
    var height: CGFloat

    var body: some View {
        let low = height < 45
        HStack(spacing: 11) {
            CardIconView(icon: .timer(timer.name), size: height > 60 ? 42 : low ? 24 : 32).foregroundStyle(CardColors.timer.accent)
            if low {
                Text(timer.name).font(.manrope(14, .semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if timer.rings > now {
                    CardCountdown(range: timer.started...timer.rings, color: CardColors.timer.accent, size: 20, trailing: true).frame(width: 86)
                } else {
                    Text("Time's up").font(.manrope(14, .bold)).foregroundStyle(CardColors.timer.accent)
                }
            } else {
                TimerText(timer: timer, now: now, size: height > 60 ? 29 : 23)
            }
            TimerButtons(timer: timer, now: now, size: height > 60 ? 42 : low ? 29 : 36)
        }
    }
}

private struct TimerText: View {
    var timer: BoardTimer
    var now: Date
    var size: CGFloat

    var body: some View {
        let colors = CardColors.timer
        VStack(alignment: .leading, spacing: 0) {
            if timer.rings > now {
                Text("\(timer.name), rings \(timer.rings.clock)").font(.manrope(size > 25 ? 14 : 12)).foregroundStyle(colors.muted)
                CardCountdown(range: timer.started...timer.rings, color: colors.accent, size: size)
            } else {
                Text(timer.name).font(.manrope(14)).foregroundStyle(colors.muted)
                Text("Time's up").font(.manrope(size * 0.75, .bold)).foregroundStyle(colors.accent).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }
}

private struct TimerButtons: View {
    var timer: BoardTimer
    var now: Date
    var size: CGFloat

    var body: some View {
        let colors = CardColors.timer
        HStack(spacing: 7) {
            if timer.rings > now {
                Button(intent: AddFiveMinutes(id: timer.id, name: timer.name, rings: timer.rings)) { round(colors.track) { Text("+5").font(.manrope(size * 0.34, .bold)) } }
                    .accessibilityLabel("+5 min")
            }
            Button(intent: StopTimer(id: timer.id)) { round(colors.accent) { Image(systemName: "stop.fill").font(.system(size: size * 0.38)).foregroundStyle(.black) } }
                .accessibilityLabel("Stop")
        }
        .buttonStyle(.plain)
    }

    private func round(_ color: Color, @ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: size, height: size).background(color, in: .circle)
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
        if let id = UUID(uuidString: id) { await Timers.shared.stop(id) }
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
        if let id = UUID(uuidString: id) { await Timers.shared.stop(id) }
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
