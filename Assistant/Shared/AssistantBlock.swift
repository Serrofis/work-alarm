import AppIntents
import SwiftUI

/// His part of the live card.
struct AssistantBlock: View {
    var spot: AssistantSpot
    var height: CGFloat

    private var card: AssistantCard { spot.card }
    private var look: AssistantLook { spot.style.look }

    var body: some View {
        Group {
            if spot.hidesNames {
                secret
            } else if let answer = card.shownAnswer {
                self.answer(answer)
            } else if height < 60 {
                line
            } else if height < 90 {
                narrow
            } else if spot.style == .red {
                red
            } else {
                black
            }
        }
        .foregroundStyle(look.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height)
        .background(look.gradient, in: .rect(cornerRadius: min(20, height * 0.36)))
        .clipShape(.rect(cornerRadius: min(20, height * 0.36)))
        .buttonStyle(.plain)
    }

    private var working: Bool { card.state == .working }
    private var headline: String { card.headline }
    private var main: AssistantButton? { working ? nil : card.buttons.first }
    /// What it is about, or why he found nothing.
    private var label: String { card.failure ?? card.label }

    private func creature(_ square: CGFloat) -> some View {
        Link(destination: AssistantLink.talk) { Creature(face: spot.face, square: square) }.accessibilityLabel("Open the assistant")
    }

    /// The button does its work, or takes it back when that is done.
    private func press(_ button: AssistantButton, @ViewBuilder _ label: (Bool) -> some View) -> some View {
        Button(intent: PressAssistant(card: card.id, button: button, undo: button.isDone)) { label(button.isDone) }
            .accessibilityLabel(button.isDone ? "Undo " + button.label : button.label)
    }

    private var black: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted)
            Text(headline).font(.manrope(20.5, .bold)).foregroundStyle(look.headline)
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                if let main { press(main) { AssistantPill(label: $0 ? "Undo" : main.label, look: look, main: true, height: 30) } }
                Link(destination: AssistantLink.talk) { AssistantPill(label: "Talk", look: look, main: main == nil, height: 30) }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .padding(EdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 82))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottomTrailing) { creature(4).padding(.trailing, 14) }
    }

    private var red: some View {
        HStack(spacing: 11) {
            creature(3)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted).lineLimit(1).minimumScaleFactor(0.7)
                Text(headline).font(.manrope(18, .bold)).foregroundStyle(look.headline).lineLimit(2).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { round(44) }
        }
        .padding(.horizontal, 13)
    }

    /// With two more blocks on the card.
    private var narrow: some View {
        HStack(spacing: 11) {
            creature(3)
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted).lineLimit(1).minimumScaleFactor(0.7)
                Text(headline).font(.manrope(16, .bold)).foregroundStyle(look.headline).lineLimit(2).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { round(38) }
        }
        .padding(.horizontal, 13)
    }

    /// With three more.
    private var line: some View {
        HStack(spacing: 11) {
            creature(2)
            Text(headline).font(.manrope(14, .bold)).foregroundStyle(look.headline).lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 7) { round(27) }
        }
        .padding(.horizontal, 13)
    }

    @ViewBuilder private func round(_ size: CGFloat) -> some View {
        Link(destination: AssistantLink.dictate) { circle("mic.fill", size, main: main == nil) }.accessibilityLabel("Talk")
        if let main { press(main) { circle($0 ? "arrow.uturn.backward" : main.symbol, size, main: true) } }
    }
    private func circle(_ image: String, _ size: CGFloat, main: Bool) -> some View {
        Image(systemName: image).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(main ? look.mainText : look.text)
            .frame(width: size, height: size).background(main ? look.main : look.other, in: .circle).contentShape(.circle)
    }

    private func answer(_ answer: AssistantAnswer) -> some View {
        let red = spot.style == .red
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if red { creature(2) }
                Text(answer.label.isEmpty ? card.label : answer.label).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted).lineLimit(1)
                Spacer(minLength: 0)
                Link(destination: AssistantLink.dictate) { Image(systemName: "mic.fill").foregroundStyle(look.muted).frame(width: 34, height: 24).contentShape(.rect) }.accessibilityLabel("Talk")
            }
            .frame(height: 24)
            VStack(alignment: .leading, spacing: 0) {
                if answer.rows.isEmpty {
                    Text(answer.text).font(.manrope(14, .semibold)).lineLimit(answer.buttons.isEmpty ? 3 : 2).minimumScaleFactor(0.85)
                    Spacer(minLength: 2)
                    if !answer.buttons.isEmpty {
                        HStack(spacing: 7) {
                            ForEach(Array(answer.buttons.prefix(2).enumerated()), id: \.element.id) { index, button in
                                press(button) { AssistantPill(label: $0 ? "Undo" : button.label, look: look, main: index == 0, height: 28, size: 13) }
                            }
                        }
                    }
                } else {
                    ForEach(Array(answer.rows.prefix(2).enumerated()), id: \.offset) { index, row in
                        if index > 0 { look.line.frame(height: 1) }
                        HStack(spacing: 9) {
                            Text(row.title).font(.manrope(15, .semibold)).minimumScaleFactor(0.75)
                            Spacer(minLength: 0)
                            if let detail = row.detail { Text(detail).font(.manrope(12.5)).foregroundStyle(look.muted) }
                            if let add = row.add {
                                press(add) { circle($0 ? "checkmark" : "plus", 27, main: !$0) }
                                    .accessibilityLabel((add.isDone ? "Undo " : "Add ") + row.title)
                            }
                        }
                        .lineLimit(1)
                        .frame(height: 36)
                    }
                }
            }
            .padding(.trailing, red ? 0 : 66)   // He stands there.
        }
        .padding(EdgeInsets(top: 7, leading: 14, bottom: 9, trailing: 13))
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottomTrailing) { if !red { creature(4).padding(.trailing, 13) } }
    }

    /// When the Lock Screen leaves out what things are called.
    private var secret: some View {
        HStack(spacing: 12) {
            creature(height < 60 ? 2 : height < 90 ? 3 : 4)
            Text("He has something for you").font(.manrope(height < 60 ? 14 : 17, .bold)).foregroundStyle(look.headline).lineLimit(height < 60 ? 1 : 2)
            Spacer(minLength: 0)
            Link(destination: AssistantLink.talk) { AssistantPill(label: "Open", look: look, main: true, height: height < 60 ? 27 : 34) }
        }
        .padding(.horizontal, 14)
    }
}
