import ActivityKit
import SwiftUI
import WidgetKit

struct LiveCardAttributes: ActivityAttributes {
    typealias ContentState = EventCard

    /// The event and its start, so that a moved event gets a new card.
    var id: String
    var opens: Date
    /// What the iPhone says when the card appears, fixed when it is scheduled.
    var alert: String
}

/// The card itself. It redraws by itself once, at the start of the event, because its content counts as stale from then on.
struct LiveCardView: View {
    var card: EventCard
    var started: Bool

    private var palette: Palette { (card.theme ?? .forest).palette }
    private var color: Color {
        switch card.kind {
        case .shift, .sleep: palette.accent
        case .event: palette.event
        case .shared: palette.heart
        }
    }
    private var range: ClosedRange<Date> { started ? card.start...max(card.end, card.start) : card.opens...max(card.start, card.opens) }
    private var heading: String {
        switch (card.kind, started) {
        case (.shift, false): "Work starts in"
        case (.shift, true): "Work ends in"
        case (.sleep, true): "Alarm in"
        case (_, false): card.title + " in"
        case (_, true): card.title + ", ends in"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(heading).lineLimit(1)
                Spacer(minLength: 12)
                Text(card.start.clock + (card.end > card.start ? "–" + card.end.clock : "")).fixedSize()
            }
            .font(.manrope(14)).foregroundStyle(palette.muted)
            HStack(alignment: .center) {
                Text(timerInterval: range, countsDown: true)
                    .font(.manrope(34, .bold)).monospacedDigit().foregroundStyle(color)
                    .frame(maxWidth: 160, alignment: .leading)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    ForEach(started ? card.after.map { ["Then", $0] } ?? [] : card.before, id: \.self) { Text($0).lineLimit(1) }
                }
                .font(.manrope(14, .semibold)).minimumScaleFactor(0.8)
            }
            ProgressView(timerInterval: range, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .progressViewStyle(.linear).tint(color)
        }
        .foregroundStyle(palette.text)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(palette.backdrop)
    }
}

extension EventCard {
    var symbol: String {
        switch kind {
        case .shift: "briefcase.fill"
        case .sleep: "bed.double.fill"
        case .event, .shared: "calendar"
        }
    }
}

struct LiveCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveCardAttributes.self) { context in
            LiveCardView(card: context.state, started: context.isStale)
                .activityBackgroundTint((context.state.theme ?? .forest).palette.background)
                .activitySystemActionForegroundColor((context.state.theme ?? .forest).palette.text)
        } dynamicIsland: { context in
            let card = context.state, end = context.isStale ? card.end : card.start
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text(card.title).lineLimit(1) }
                DynamicIslandExpandedRegion(.trailing) { Text(end.clock) }
                DynamicIslandExpandedRegion(.bottom) { Text(timerInterval: min(card.opens, end)...end, countsDown: true).font(.title.bold()) }
            } compactLeading: {
                Image(systemName: card.symbol)
            } compactTrailing: {
                Text(end.clock)
            } minimal: {
                Image(systemName: card.symbol)
            }
        }
    }
}
