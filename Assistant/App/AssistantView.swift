import SwiftUI

/// Above the tabs, on every one of them.
struct AssistantBar: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var assistant = Assistant.shared
    /// Opens his screen, listening or not.
    var open: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button { open(false) } label: {
                HStack(spacing: 11) {
                    Creature(face: assistant.feed?.face(at: .now) ?? .watch, square: 2)
                    Text("Ask or tell me anything").font(.manrope(15)).foregroundStyle(palette.muted).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
            .accessibilityLabel("Open the assistant")
            Button { open(true) } label: {
                Image(systemName: "mic.fill").foregroundStyle(palette.accent).frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Talk to the assistant")
        }
        .buttonStyle(.plain)
        .padding(.leading, 16).padding(.trailing, 6)
    }
}

struct AssistantView: View {
    private enum Part: String, CaseIterable { case talk = "Talk", sent = "Sent", about = "About you" }

    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var assistant = Assistant.shared
    /// Starts with the microphone on.
    var listens = false
    @State private var part: Part = {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "page") {   // For screenshots.
        case "sent": return .sent
        case "about": return .about
        default: break
        }
        #endif
        return .talk
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Assistant").font(.manrope(29, .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).foregroundStyle(palette.accent).frame(width: 44, height: 44)
            }
            .padding(.horizontal, 24).padding(.top, 14)
            Picker("Part", selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).padding(.horizontal, 24).padding(.vertical, 8)
            if let problem = assistant.problem {
                Label(problem, systemImage: "exclamationmark.triangle").notice(palette.event).padding(.horizontal, 24)
            }
            switch part {
            case .talk: TalkPage(listens: listens)
            case .sent: SentPage()
            case .about: AboutPage()
            }
        }
        .font(.manrope(16))
        .foregroundStyle(palette.text)
        .background(palette.backdrop.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }
}

// MARK: Talk

private struct TalkPage: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var assistant = Assistant.shared
    @StateObject private var dictation = Dictation()
    @AppStorage("dictationLanguage") private var language = ""
    var listens: Bool
    @State private var typed = ""
    @State private var started = false
    @FocusState private var typing: Bool

    private var look: AssistantLook { (assistant.feed?.style ?? .black).look }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                let cards = assistant.feed?.cards(at: .now) ?? []
                if assistant.talk.isEmpty && cards.isEmpty && !assistant.thinking {
                    Text("Ask about your day, or tell him what to remember.").foregroundStyle(palette.muted).padding(.top, 40)
                }
                ForEach(assistant.talk) { message in
                    if message.mine { mine(message.answer.text) } else { his { AnswerView(answer: message.answer, card: nil, look: look) } }
                }
                ForEach(cards.reversed()) { card in his { CardView(card: card, look: look) } }
                if assistant.thinking { his(.read) { Text("Looking").foregroundStyle(look.muted) } }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { bar }
        .task {
            await assistant.loadTalk()
            await assistant.refresh()
        }
        .task {
            guard !started else { return }
            started = true
            if listens { await dictation.start(language: language) } else if !ProcessInfo.processInfo.arguments.contains("-demo") { typing = true }
        }
        .onChange(of: dictation.text) { _, words in if dictation.isListening { typed = words } }
        .onDisappear { dictation.stop() }
    }

    private func mine(_ text: String) -> some View {
        Text(text).padding(.horizontal, 15).padding(.vertical, 10)
            .background(palette.track, in: .rect(cornerRadii: .init(topLeading: 19, bottomLeading: 19, bottomTrailing: 5, topTrailing: 19)))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 60)
    }

    private func his(_ face: AssistantFace = .watch, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .bottom, spacing: 9) {
            Creature(face: face, square: 2)
            content()
                .foregroundStyle(look.text)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(look.gradient, in: .rect(cornerRadii: .init(topLeading: 19, bottomLeading: 5, bottomTrailing: 19, topTrailing: 19)))
        }
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem = dictation.problem { Text(problem).font(.manrope(14)).foregroundStyle(palette.event).padding(.horizontal, 8) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(dictation.isListening ? "Listening" : "Ask or tell me anything", text: $typed, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($typing)
                    .submitLabel(.send)
                    .onChange(of: typed) { _, text in
                        // Return sends, though a field with several lines would start a new one.
                        if text.hasSuffix("\n") && typing { send() }
                    }
                    .padding(.vertical, 11)
                let sends = !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !dictation.isListening
                Button {
                    if sends { send() } else if dictation.isListening { dictation.stop() } else {
                        typing = false
                        Task { await dictation.start(language: language) }
                    }
                } label: {
                    Image(systemName: sends ? "arrow.up" : dictation.isListening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(look.mainText)
                        .frame(width: 38, height: 38).background(look.main, in: .circle)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(sends && assistant.thinking)
                .accessibilityLabel(sends ? "Send" : dictation.isListening ? "Stop listening" : "Speak")
            }
            .padding(.leading, 18).padding(.trailing, 4)
            .background(palette.raised, in: .rect(cornerRadius: 23))
            .overlay { RoundedRectangle(cornerRadius: 23).strokeBorder(palette.line) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(palette.background)
    }

    private func send() {
        guard !assistant.thinking else { return }
        let text = typed
        dictation.stop()
        typed = ""
        Task { await assistant.say(text) }
    }
}

/// One thing he noticed, with all of what he found.
private struct CardView: View {
    var card: AssistantCard
    var look: AssistantLook

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !card.label.isEmpty { Text(card.label).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted) }
            Text(card.title).font(.manrope(18, .bold)).foregroundStyle(look.headline)
            if !card.detail.isEmpty { Text(card.detail) }
            if let failure = card.failure { Text(failure).foregroundStyle(look.muted) }
            if card.state == .working {
                Text("Looking").foregroundStyle(look.muted)
            } else if let answer = card.shownAnswer {
                look.line.frame(height: 1).padding(.vertical, 3)
                AnswerView(answer: answer, card: card.id, look: look)
            }
            if card.state == .open { AssistantButtons(buttons: card.buttons, card: card.id, look: look) }
        }
    }
}

/// What he found: words, a list, buttons and where it comes from. His words are shown as they are, never as links.
private struct AnswerView: View {
    var answer: AssistantAnswer
    var card: String?
    var look: AssistantLook

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !answer.label.isEmpty { Text(answer.label).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted) }
            if !answer.text.isEmpty { Text(verbatim: answer.text).textSelection(.enabled) }
            ForEach(Array(answer.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: row.title).font(.manrope(16, .semibold))
                        if let detail = row.detail, !detail.isEmpty { Text(verbatim: detail).font(.manrope(14)).foregroundStyle(look.muted) }
                    }
                    Spacer(minLength: 0)
                    if let add = row.add { AssistantButtons(buttons: [add], card: card, look: look, row: row.title) }
                }
            }
            AssistantButtons(buttons: answer.buttons, card: card, look: look)
            ForEach(answer.links, id: \.self) { link in
                Link(destination: link) { Label(link.host() ?? "", systemImage: "arrow.up.right").font(.manrope(14)) }.foregroundStyle(look.muted)
            }
        }
    }
}

private struct AssistantButtons: View {
    @ObservedObject private var assistant = Assistant.shared
    var buttons: [AssistantButton]
    var card: String?
    var look: AssistantLook
    /// What it adds, when the button is only a +.
    var row: String?

    var body: some View {
        if !buttons.isEmpty {
            Flow(spacing: 7) {
                ForEach(Array(buttons.enumerated()), id: \.element.id) { index, button in
                    let undoes = button.isDone && assistant.canUndo(button.id, card: card)
                    Button {
                        Task { if button.isDone { await assistant.undo(button.id, card: card) } else { await assistant.press(button.id, card: card) } }
                    } label: {
                        if row != nil && !button.isDone {
                            Image(systemName: "plus").font(.system(size: 15, weight: .bold)).foregroundStyle(look.mainText)
                                .frame(width: 34, height: 34).background(look.main, in: .circle)
                        } else {
                            AssistantPill(label: button.isDone ? undoes ? "Undo" : "Added" : button.label, look: look, main: index == 0 && !button.isDone)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(assistant.isPressing(button.id, card: card) || button.isDone && !undoes)
                    .opacity(assistant.isPressing(button.id, card: card) ? 0.5 : 1)
                    .accessibilityLabel(button.isDone ? "\(undoes ? "Undo" : "Added") \(row ?? button.label)" : row.map { "Add " + $0 } ?? button.label)
                }
            }
        }
    }
}

// MARK: Sent

private struct SentPage: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var assistant = Assistant.shared

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(assistant.sent) { card in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.at, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.manrope(13)).foregroundStyle(palette.muted)
                            + Text(", " + card.at.clock).font(.manrope(13)).foregroundStyle(palette.muted)
                        Text(card.title).font(.manrope(17, .bold))
                        if !card.detail.isEmpty { Text(card.detail) }
                        if !card.why.isEmpty { Text("Why: " + card.why).font(.manrope(14)).foregroundStyle(palette.muted) }
                    }
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { palette.line.frame(height: 1) }
                }
                if assistant.sent.isEmpty { Text("Nothing in the last 30 days.").foregroundStyle(palette.muted).padding(.top, 20) }
            }
            .padding(.horizontal, 24).padding(.vertical, 8)
        }
        .refreshable { await assistant.loadSent() }
        .task { await assistant.loadSent() }
    }
}

// MARK: About you

private struct AboutPage: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var assistant = Assistant.shared
    @AppStorage("dictationLanguage") private var language = ""

    private static let readable = [("calendar", "Calendar and shifts"), ("weather", "Weather"), ("sleep", "Sleep and steps"), ("media", "What you read, watch and play"), ("news", "Headlines"), ("box", "The box")]

    var body: some View {
        ScrollView {
            if let about = assistant.about {
                VStack(alignment: .leading, spacing: 12) {
                    heading("Card style")
                    HStack(spacing: 12) { ForEach(AssistantStyle.allCases, id: \.self) { style($0, about.style == $0) } }
                    heading("Tell me about")
                    Words(words: about.tell, add: "Something to hear about") { words in assistant.change { $0.tell = words } }
                    heading("Never")
                    Words(words: about.never, add: "Something never to mention") { words in assistant.change { $0.never = words } }
                    heading("What Claude may read")
                    VStack(spacing: 0) {
                        ForEach(Self.readable, id: \.0) { key, name in
                            toggle(name, about.read[key] ?? false) { on in assistant.change { $0.read[key] = on } }
                        }
                        ForEach(["Notes", "Mail"], id: \.self) { name in
                            HStack { Text(name); Spacer(); Text("Later") }.foregroundStyle(palette.muted).row()
                        }
                    }
                    Text("What he reads goes to Claude, which does his thinking. Notes and mail are off.").font(.manrope(14)).foregroundStyle(palette.muted)
                    heading("How often")
                    VStack(spacing: 0) {
                        toggle("Quiet while you sleep", about.quiet) { on in assistant.change { $0.quiet = on } }
                        Stepper("Up to \(about.perDay) things a day", value: Binding(get: { about.perDay }, set: { new in assistant.change { $0.perDay = new } }), in: 0...20).row()
                        Stepper("Asks Claude up to \(about.claudeMax) times", value: Binding(get: { about.claudeMax }, set: { new in assistant.change { $0.claudeMax = new } }), in: 0...300, step: 10).row()
                        if let used = assistant.feed?.used?.today { HStack { Text("Asked today"); Spacer(); Text("\(used)") }.foregroundStyle(palette.muted).row() }
                    }
                    heading("On this iPhone")
                    VStack(spacing: 0) {
                        toggle("On the live card", assistant.showsOnCard) { assistant.showsOnCard = $0 }
                        HStack {
                            Text("I speak")
                            Spacer()
                            Picker("I speak", selection: $language) { ForEach(Dictation.languages, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden()
                        }
                        .row()
                    }
                    Text("To let him update the live card by himself, make an automation in Shortcuts at the times you like, with the action Refresh the assistant.")
                        .font(.manrope(14)).foregroundStyle(palette.muted)
                }
                .padding(.horizontal, 24).padding(.bottom, 30)
            } else if assistant.problem == nil {
                ProgressView().padding(.top, 40)
            }
        }
        .task { await assistant.loadAbout() }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.manrope(14, .semibold)).foregroundStyle(palette.muted).padding(.top, 12).accessibilityAddTraits(.isHeader)
    }

    private func toggle(_ name: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Toggle(name, isOn: Binding(get: { on }, set: set)).padding(.trailing, 2).row()
    }

    private func style(_ style: AssistantStyle, _ chosen: Bool) -> some View {
        Button { assistant.change { $0.style = style } } label: {
            VStack(spacing: 9) {
                Text("Both free\nfrom 18:00").font(.manrope(15, .bold)).foregroundStyle(style.look.headline)
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
                    .overlay(alignment: .bottomTrailing) { Creature(square: 3).padding(.trailing, 12) }
                    .background(style.look.gradient, in: .rect(cornerRadius: 18))
                    .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(chosen ? palette.accent : palette.line, lineWidth: chosen ? 3 : 1) }
                Label(style.name, systemImage: chosen ? "largecircle.fill.circle" : "circle").foregroundStyle(chosen ? palette.accent : palette.text)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Words side by side, with one more to add. A tap on a word asks before it goes.
private struct Words: View {
    @Environment(\.palette) private var palette
    var words: [String]
    var add: String
    var change: ([String]) -> Void
    @State private var asking = false
    @State private var typed = ""

    var body: some View {
        Flow(spacing: 8) {
            ForEach(words, id: \.self) { word in
                Menu { Button("Remove", systemImage: "trash", role: .destructive) { change(words.filter { $0 != word }) } } label: { chip(word, palette.text) }
            }
            Button { asking = true } label: { chip("+ Add", palette.accent) }.accessibilityLabel("Add. " + add)
        }
        .buttonStyle(.plain)
        .alert(add, isPresented: $asking) {
            TextField("For example, concerts", text: $typed)
            Button("Add") {
                let word = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                if !word.isEmpty && !words.contains(word) { change(words + [word]) }
                typed = ""
            }
            Button("Cancel", role: .cancel) { typed = "" }
        }
    }

    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text).font(.manrope(15, .semibold)).foregroundStyle(color).padding(.horizontal, 14).padding(.vertical, 10).background(palette.track, in: .capsule)
    }
}
