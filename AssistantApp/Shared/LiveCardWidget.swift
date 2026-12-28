import ActivityKit
import SwiftUI
import WidgetKit

struct LiveCardAttributes: ActivityAttributes {
    typealias ContentState = LiveCard
    var opens: Date
}

struct LiveCardWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveCardAttributes.self) { context in
            LiveCardView(card: context.state, changed: context.isStale)
                .activityBackgroundTint(.clear)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let face = context.state.main(at: context.state.now(changed: context.isStale)).face
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { LiveCardView(card: context.state, changed: context.isStale) }
            } compactLeading: {
                Creature(face: face, square: 1.5)
            } compactTrailing: {
                Image(systemName: "mic.fill").foregroundStyle(context.state.style.look.main)
            } minimal: {
                Creature(face: face, square: 1.5)
            }
            .widgetURL(AssistantLink.dictate)
        }
    }
}

extension LiveCard {
    /// A card that iOS redraws has reached its next change.
    func now(changed: Bool) -> Date { changed ? max(.now, changes ?? .now) : .now }
}

extension LiveCard.Main {
    var face: AssistantFace {
        switch self {
        case .home: .watch
        case .thinking: .read
        case .reply: .report
        case let .thing(card): card.state == .working ? .read : .report
        }
    }
}

struct LiveCardView: View {
    private static let full: CGFloat = 160, gap: CGFloat = 4

    var card: LiveCard
    var changed = false

    private var look: AssistantLook { card.style.look }

    var body: some View {
        let now = card.now(changed: changed), main = card.main(at: now), second = card.second(at: now)
        let height = LiveCard.height(of: main, alone: second == nil)
        VStack(spacing: Self.gap) {
            Group {
                switch main {
                case .home: home
                case let .thinking(asked): thinking(asked)
                case let .reply(reply): self.reply(reply)
                case let .thing(thing): ThingBlock(card: thing, style: card.style, hidesNames: card.hidesNames, now: now)
                }
            }
            .block(look, height)
            if let second {
                ThingLine(card: second, look: look, hidesNames: card.hidesNames, now: now, oneLine: height > 100).block(look, min(62, Self.full - Self.gap - height))
            }
        }
        .dynamicTypeSize(.large)
        .buttonStyle(.plain)
    }

    private func him(_ face: AssistantFace) -> some View {
        Link(destination: AssistantLink.talk) { Creature(face: face, square: 4) }.accessibilityLabel("Open the assistant").padding(.trailing, 14)
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Ask me anything").font(.manrope(20.5, .bold)).foregroundStyle(look.headline)
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                TalkLink(look: look, main: true, height: 36)
                Link(destination: AssistantLink.talk) { AssistantPill(label: "Type", look: look, height: 36) }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 11, trailing: 82))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottomTrailing) { him(.watch) }
    }

    private func thinking(_ asked: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if !card.hidesNames { Text(asked).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted) }
            Text("Looking").font(.manrope(20.5, .bold)).foregroundStyle(look.headline)
        }
        .lineLimit(1)
        .padding(EdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 82))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) { him(.read) }
    }

    private func reply(_ reply: LiveCard.Reply) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if card.hidesNames {
                Text("He answered you").font(.manrope(20.5, .bold)).foregroundStyle(look.headline).lineLimit(1)
            } else {
                Text(reply.asked).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted).lineLimit(1)
                Link(destination: AssistantLink.talk) {
                    Text(reply.text).font(.manrope(14.5, .semibold)).foregroundStyle(look.text).lineLimit(5).minimumScaleFactor(0.78).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 2)
            HStack(spacing: 7) {
                TalkLink(look: look, main: reply.button == nil || card.hidesNames, height: 30)
                if let button = reply.button, !card.hidesNames {
                    Button(intent: PressAssistant(card: nil, button: button)) { AssistantPill(label: button.isDone ? "Undo" : button.label, look: look, main: true, height: 30) }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(EdgeInsets(top: 7, leading: 14, bottom: 9, trailing: 82))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) { him(.report) }
    }
}

private extension View {
    func block(_ look: AssistantLook, _ height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(20, height * 0.36))
        return foregroundStyle(look.text).frame(maxWidth: .infinity).frame(height: height).background(look.gradient, in: shape).clipShape(shape)
    }
}

/// Opens the app with the microphone on. An app can't listen on the Lock Screen itself.
private struct TalkLink: View {
    var look: AssistantLook
    var main = false
    var height: CGFloat

    var body: some View {
        Link(destination: AssistantLink.dictate) { AssistantPill(label: "Talk", look: look, main: main, height: height, icon: "mic.fill") }.accessibilityLabel("Talk")
    }
}

/// Something he put on the card, with him and Talk.
private struct ThingBlock: View {
    var card: AssistantCard
    var style: AssistantStyle
    var hidesNames: Bool
    var now: Date

    private var look: AssistantLook { style.look }
    private var main: AssistantButton? { card.state == .working ? nil : card.buttons.first }

    var body: some View {
        if hidesNames {
            HStack(spacing: 12) {
                Text("He has something for you").font(.manrope(17, .bold)).foregroundStyle(look.headline).lineLimit(2)
                Spacer(minLength: 0)
                TalkLink(look: look, main: true, height: 34)
            }
            .padding(.horizontal, 14)
        } else if let answer = card.shownAnswer {
            found(answer)
        } else if style == .red {
            red
        } else {
            black
        }
    }

    private func him(_ square: CGFloat) -> some View {
        Link(destination: AssistantLink.talk) { Creature(face: card.state == .working ? .read : .report, square: square) }.accessibilityLabel("Open the assistant")
    }

    private var black: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(card.smallLine).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted)
            CardHeadline(card: card, now: now, size: 20.5, color: look.headline)
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                if let main { PressButton(card: card, button: main) { AssistantPill(label: $0 ? "Undo" : main.label, look: look, main: !card.pinned, height: 30) } }
                TalkLink(look: look, main: main == nil || card.pinned, height: 30)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .padding(EdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 82))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottomTrailing) { him(4).padding(.trailing, 14) }
    }

    private var red: some View {
        HStack(spacing: 11) {
            him(3)
            VStack(alignment: .leading, spacing: 1) {
                Text(card.smallLine).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted).lineLimit(1)
                CardHeadline(card: card, now: now, size: 18, color: look.headline).lineLimit(2)
            }
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
            Link(destination: AssistantLink.dictate) { CardCircle(image: "mic.fill", size: 44, look: look, main: main == nil) }.accessibilityLabel("Talk")
            if let main { PressButton(card: card, button: main) { CardCircle(image: $0 ? "arrow.uturn.backward" : main.symbol, size: 44, look: look, main: true) } }
        }
        .padding(.horizontal, 13)
    }

    private func found(_ answer: AssistantAnswer) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(answer.label.isEmpty ? card.label : answer.label).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted).lineLimit(1)
                Spacer(minLength: 0)
                Link(destination: AssistantLink.dictate) { Image(systemName: "mic.fill").frame(width: 44, height: 26).contentShape(.rect) }.accessibilityLabel("Talk")
            }
            .frame(height: 26)
            Group {
                if answer.rows.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(answer.text).font(.manrope(14, .semibold)).lineLimit(answer.buttons.isEmpty ? 4 : 2).minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        HStack(spacing: 7) {
                            ForEach(Array(answer.buttons.prefix(2).enumerated()), id: \.element.id) { index, button in
                                PressButton(card: card, button: button) { AssistantPill(label: $0 ? "Undo" : button.label, look: look, main: index == 0, height: 28, size: 13) }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(answer.rows.prefix(2).enumerated()), id: \.offset) { index, row in
                            if index > 0 { look.line.frame(height: 1) }
                            HStack(spacing: 9) {
                                Text(row.title).font(.manrope(15, .semibold)).minimumScaleFactor(0.75)
                                Spacer(minLength: 0)
                                if let detail = row.detail { Text(detail).font(.manrope(12.5)).foregroundStyle(look.muted) }
                                if let add = row.add {
                                    PressButton(card: card, button: add) { CardCircle(image: $0 ? "checkmark" : "plus", size: 27, look: look, main: !$0) }
                                        .accessibilityLabel((add.isDone ? "Undo " : "Add ") + row.title)
                                }
                            }
                            .lineLimit(1)
                            .frame(height: 36)
                        }
                    }
                }
            }
            .padding(.trailing, 66)   // He stands there.
        }
        .padding(EdgeInsets(top: 7, leading: 14, bottom: 9, trailing: 13))
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottomTrailing) { him(4).padding(.trailing, 13) }
    }
}

/// One more thing, below.
private struct ThingLine: View {
    var card: AssistantCard
    var look: AssistantLook
    var hidesNames: Bool
    var now: Date
    var oneLine: Bool

    var body: some View {
        HStack(spacing: 11) {
            let layout = oneLine ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 9)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            layout {
                if oneLine && !hidesNames { CardHeadline(card: card, now: now, size: 14.5, color: look.headline).frame(width: card.countTo == nil ? nil : 66, alignment: .leading).layoutPriority(1) }   // A countdown has no size of its own, and asking for it leaves the whole card empty.
                Text(hidesNames ? "One more thing" : card.smallLine).font(.manrope(12, .semibold)).foregroundStyle(look.muted)
                if !oneLine && !hidesNames { CardHeadline(card: card, now: now, size: 15.5, color: look.headline) }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !hidesNames, card.state != .working, let button = card.buttons.first {
                PressButton(card: card, button: button) { CardCircle(image: $0 ? "arrow.uturn.backward" : button.symbol, size: oneLine ? 27 : 32, look: look, main: false) }
            }
        }
        .padding(.horizontal, 14)
    }
}

/// The time left to what it counts down to, or its words.
private struct CardHeadline: View {
    var card: AssistantCard
    var now: Date
    var size: CGFloat
    var color: Color

    var body: some View {
        Group {
            if card.state != .working, let end = card.countTo, end > now {
                Text(timerInterval: now...end, countsDown: true).monospacedDigit()
            } else {
                Text(card.countTo == nil || card.state == .working ? card.headline : "Now")
            }
        }
        .font(.manrope(size, .bold)).foregroundStyle(color)
    }
}

private extension AssistantCard {
    /// Above the headline. With a countdown that is what it's for.
    var smallLine: String {
        if let failure { return failure }
        if let countTo { return title + ", " + countTo.clock }
        return pinned && !detail.isEmpty ? detail : label
    }
}

/// Does its work, or takes it back when that is done.
private struct PressButton<Content: View>: View {
    var card: AssistantCard
    var button: AssistantButton
    @ViewBuilder var label: (Bool) -> Content

    var body: some View {
        Button(intent: PressAssistant(card: card.id, button: button)) { label(button.isDone) }
            .accessibilityLabel(button.isDone ? "Undo " + button.label : button.label)
    }
}

private struct CardCircle: View {
    var image: String
    var size: CGFloat
    var look: AssistantLook
    var main: Bool

    var body: some View {
        Image(systemName: image).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(main ? look.mainText : look.text)
            .frame(width: size, height: size).background(main ? look.main : look.other, in: .circle).contentShape(.circle)
    }
}
