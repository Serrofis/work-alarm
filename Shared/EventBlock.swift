import SwiftUI

/// An event that has the whole card.
struct EventCardView: View {
    var card: EventCard
    var now: Date

    private var started: Bool { card.start <= now }
    private var range: ClosedRange<Date> { card.range(at: now) }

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
                    CardCountdown(range: card.countdown(at: now), color: colors.accent)
                }
                if !started {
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
                CardCountdown(range: card.countdown(at: now), color: colors.accent)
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
                CardCountdown(range: card.countdown(at: now), color: colors.accent)
                Text(started ? "It rings at \(card.end.clock)" : "\((card.end.timeIntervalSince(card.start) / 3600).formatted()) h until the alarm at \(card.end.clock)")
                    .font(.manrope(14, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .card(colors)
    }
}

/// An event that shares the card.
struct EventBlock: View {
    var card: EventCard
    var now: Date
    var height: CGFloat

    var body: some View {
        let started = card.start <= now
        let tall = height > 60, low = height < 45
        HStack(spacing: 11) {
            CardIconView(icon: card.icon, size: tall ? 42 : low ? 24 : 32).foregroundStyle(card.colors.accent)
            if low {
                Text(card.heading(started: started)).font(.manrope(14, .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                CardCountdown(range: card.countdown(at: now), color: card.colors.accent, size: 20, trailing: true).frame(width: 92)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(card.heading(started: started)).font(.manrope(tall ? 14 : 12, .semibold)).foregroundStyle(card.colors.muted)
                    CardCountdown(range: card.countdown(at: now), color: card.colors.accent, size: height > 70 ? 29 : tall ? 26 : 23)
                }
                if tall && started && card.end > card.start {
                    VStack(spacing: 6) {
                        HStack { Text(card.start.clock); Spacer(); Text(card.end.clock) }.font(.manrope(13, .bold))
                        CardBar(range: card.range(at: now), color: card.colors.accent)
                    }
                    .frame(width: 112)
                } else {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(card.start.clock + (card.end > card.start ? "–" + card.end.clock : "")).font(.manrope(13, .bold))
                        if tall && !started, let more = card.before.first { Text(more).font(.manrope(12)).foregroundStyle(card.colors.muted) }
                    }
                    .minimumScaleFactor(0.8)
                    .frame(width: 104, alignment: .trailing)
                }
            }
        }
        .lineLimit(1)
    }
}

extension EventCard {
    var colors: CardColors {
        switch kind {
        case .shift: .work
        case .event: .event
        case .shared: .shared
        case .sleep: .sleep
        }
    }
    var icon: CardIcon {
        switch kind {
        case .shift: .work
        case .event: .event
        case .shared: .heart
        case .sleep: .moon
        }
    }

    func heading(started: Bool) -> String {
        switch kind {
        case .shift: started ? "Work ends in" : "Work starts in"
        case .sleep: started ? "Alarm in" : "Time to sleep in"
        case .event, .shared: title + (started ? " ends in" : " in")
        }
    }

    /// The stretch the bar runs through: from when the card appears to the start, and then to the end.
    func range(at now: Date) -> ClosedRange<Date> { start <= now ? start...max(end, start) : opens...max(start, opens) }

    /// The same for the time left, which would stand still before the range begins.
    func countdown(at now: Date) -> ClosedRange<Date> {
        let range = range(at: now)
        return min(range.lowerBound, now)...range.upperBound
    }
}
