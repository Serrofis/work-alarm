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

    private var range: ClosedRange<Date> { started ? card.start...max(card.end, card.start) : card.opens...max(card.start, card.opens) }

    var body: some View {
        switch card.kind {
        case .shift: work(.work)
        case .event: event(.event, .event)
        case .shared: event(.shared, .heart)
        case .sleep: sleep(.sleep)
        }
    }

    private func icon(_ icon: CardIcon, _ colors: CardColors, _ size: CGFloat) -> some View {
        CardIconView(icon: icon, size: size).foregroundStyle(colors.accent)
    }

    /// What stands to the right of the countdown. Its width is fixed, because the countdown takes all it can get.
    private func side(_ width: CGFloat, @ViewBuilder _ lines: () -> some View) -> some View {
        VStack(alignment: .trailing, spacing: 1, content: lines)
            .font(.manrope(14)).lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: width, alignment: .trailing)
    }

    /// The way through the shift, with a time at both ends.
    private func work(_ colors: CardColors) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 13) {
                icon(.work, colors, 50)
                VStack(alignment: .leading, spacing: 0) {
                    Text(started ? "Work ends in" : "Work starts in").font(.manrope(14)).foregroundStyle(colors.muted)
                    CardCountdown(range: range, color: colors.accent)
                }
                if started, let after = card.after {
                    side(104) {
                        Text(after).font(.manrope(14, .bold))
                        if let time = card.afterTime { Text("at " + time).foregroundStyle(colors.muted) }
                    }
                } else if !started {
                    side(104) { ForEach(card.before, id: \.self) { Text($0) } }
                }
            }
            HStack(spacing: 9) {
                Text(range.lowerBound.clock)
                CardBar(range: range, color: colors.accent)
                Text(range.upperBound.clock)
            }
            .font(.manrope(14, .bold))
        }
        .card(colors)
    }

    private func event(_ colors: CardColors, _ symbol: CardIcon) -> some View {
        let times = card.start.clock + (card.end > card.start ? "–" + card.end.clock : "")
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(card.title).font(.manrope(17, .bold))
                    Text(times + (started ? ", ends in" : ", starts in")).font(.manrope(14)).foregroundStyle(colors.muted)
                }
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(card.title), \(times), \(started ? "ends in" : "starts in")")
                Spacer(minLength: 0)
                icon(symbol, colors, 44)
            }
            HStack(spacing: 12) {
                CardCountdown(range: range, color: colors.accent)
                if !started && !card.before.isEmpty { side(150) { ForEach(card.before, id: \.self) { Text($0).fontWeight(.semibold) } } }
            }
            CardBar(range: range, color: colors.accent)
        }
        .card(colors, vertical: 12)
    }

    private func sleep(_ colors: CardColors) -> some View {
        HStack(spacing: 14) {
            icon(.moon, colors, 66)
            VStack(alignment: .leading, spacing: 0) {
                Text(started ? "Alarm in" : "Time to sleep in").font(.manrope(14)).foregroundStyle(colors.muted)
                CardCountdown(range: range, color: colors.accent)
                Text(started ? "It rings at \(card.end.clock)" : "\((card.end.timeIntervalSince(card.start) / 3600).formatted()) h until the alarm at \(card.end.clock)")
                    .font(.manrope(14, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .card(colors)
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
