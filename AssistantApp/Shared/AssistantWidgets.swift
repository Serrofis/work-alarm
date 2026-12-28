import AppIntents
import SwiftUI
import WidgetKit

enum AssistantKind {
    static let all = ["assistant", "assistantSmall", "assistantTalk", "assistantLine"]
    static func reload() { for kind in all { WidgetCenter.shared.reloadTimelines(ofKind: kind) } }
}

struct AssistantEntry: TimelineEntry {
    var date: Date
    var feed: AssistantFeed?
    var problem: String?
    var hidesNames = false

    /// What to say when he has nothing.
    var empty: String { feed == nil ? problem ?? "Nothing yet" : "Nothing right now" }
}

/// Edit Widget offers to paste a key, for installs that can't hand it over.
struct AssistantWidgetSettings: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Assistant"

    @Parameter(title: "Widget key") var key: String?
}

/// His widgets ask the box themselves, with the key that the app or one of them was given. They share one question.
actor AssistantSource {
    static let shared = AssistantSource()
    static let help = "Tap Copy widget key under About you in the app. Then hold this widget, tap Edit Widget and paste it."

    private var running: Task<AssistantEntry, Never>?
    private var last: AssistantEntry?

    func read(pasted: String?) async -> AssistantEntry {
        if let pasted, !pasted.isEmpty {
            guard let data = Data(base64Encoded: pasted, options: .ignoreUnknownCharacters), let access = try? JSONDecoder().decode(WidgetAccess.self, from: data) else {
                return AssistantEntry(date: .now, problem: "That key isn't complete. " + Self.help)
            }
            if access != Keychain.load(WidgetAccess.self, .pastedKey), Keychain.save(access, .pastedKey) {
                last = nil
                AssistantKind.reload()   // The other widgets can use it too.
            }
        }
        if let last, last.feed != nil, abs(last.date.timeIntervalSinceNow) < 4 { return last }
        if let running { return await running.value }
        let task = Task { await Self.fetch() }
        running = task
        let entry = await task.value
        running = nil
        last = entry
        return entry
    }

    private static func fetch() async -> AssistantEntry {
        let defaults = UserDefaults.standard
        guard let access = Keychain.load(WidgetAccess.self, .widgetKey) ?? Keychain.load(WidgetAccess.self, .pastedKey) else {
            return AssistantEntry(date: .now, problem: help)
        }
        let hides = access.hidesNames ?? false
        if let data = try? await Box.send(access.connection.feed), let feed = try? JSONDecoder().decode(AssistantFeed.self, from: data) {
            defaults.set(data, forKey: "assistantFeed")
            return AssistantEntry(date: .now, feed: feed, hidesNames: hides)
        }
        let old = defaults.data(forKey: "assistantFeed").flatMap { try? JSONDecoder().decode(AssistantFeed.self, from: $0) }
        return AssistantEntry(date: .now, feed: old, problem: "He isn't answering", hidesNames: hides)
    }
}

struct AssistantProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> AssistantEntry { AssistantEntry(date: .now, feed: .sample) }

    func snapshot(for settings: AssistantWidgetSettings, in context: Context) async -> AssistantEntry {
        context.isPreview ? AssistantEntry(date: .now, feed: .sample) : await AssistantSource.shared.read(pasted: settings.key)
    }

    func timeline(for settings: AssistantWidgetSettings, in context: Context) async -> Timeline<AssistantEntry> {
        let now = await AssistantSource.shared.read(pasted: settings.key)
        // Again when a card is over, in case the iPhone doesn't come back in time.
        let ends = Set((now.feed?.cards ?? []).compactMap(\.until)).filter { $0 > now.date }.sorted()
        let entries = [now] + ends.map { AssistantEntry(date: $0, feed: now.feed, problem: now.problem, hidesNames: now.hidesNames) }
        let looking = now.feed?.cards(at: now.date).contains { $0.state == .working } ?? false
        return Timeline(entries: entries, policy: .after(now.date.addingTimeInterval(looking ? 60 : 17 * 60)))
    }
}

extension AssistantFeed {
    /// For the widget gallery and the time before the first answer.
    static let sample: AssistantFeed = {
        func card(_ id: String, _ label: String, _ title: String, _ detail: String, _ button: String) -> AssistantCard {
            AssistantCard(id: id, at: .now, label: label, title: title, detail: detail, buttons: [AssistantButton(id: id, kind: "lookup", label: button)])
        }
        return AssistantFeed(looked: Milliseconds(date: .now), face: .report, cards: [
            card("1", "Tonight, dry until 21:00", "Both free from 18:00", "Dry until 21:00", "Find something"),
            card("2", "Concert", "A band you play is coming", "Athens, Friday 16 April", "Go read it"),
            card("3", "Sleep", "You slept 5 h 20 min", "Work is at 07:00 again", "Lighten my day"),
        ])
    }()
}

// MARK: Home Screen

struct AssistantWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "assistant", intent: AssistantWidgetSettings.self, provider: AssistantProvider()) { entry in
            AssistantWidgetView(entry: entry).assistantBackground(entry)
        }
        .configurationDisplayName("Assistant")
        .description("What matters now, with buttons.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

struct AssistantSmallWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "assistantSmall", intent: AssistantWidgetSettings.self, provider: AssistantProvider()) { entry in
            AssistantSmallView(entry: entry).assistantBackground(entry).widgetURL(AssistantLink.talk)
        }
        .configurationDisplayName("Assistant, one thing")
        .description("The one thing that matters now.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

struct AssistantTalkWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "assistantTalk", intent: AssistantWidgetSettings.self, provider: AssistantProvider()) { entry in
            AssistantTalkView(entry: entry).assistantBackground(entry).widgetURL(AssistantLink.dictate)
        }
        .configurationDisplayName("Talk")
        .description("Opens the assistant, listening.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

private extension View {
    func assistantBackground(_ entry: AssistantEntry) -> some View { containerBackground(for: .widget) { (entry.feed?.style ?? .black).look.gradient } }
}

/// In his colours, or in one when the Home Screen is tinted or clear.
private struct WidgetCreature: View {
    @Environment(\.widgetRenderingMode) private var mode
    var face: AssistantFace
    var square: CGFloat

    var body: some View { Creature(face: face, square: square, oneColour: mode != .fullColor).widgetAccentable() }
}

struct AssistantWidgetView: View {
    var entry: AssistantEntry

    var body: some View {
        let look = (entry.feed?.style ?? .black).look
        let cards = entry.feed?.cards(at: entry.date) ?? []
        let first = entry.feed?.featured(at: entry.date)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(first?.heading ?? "Assistant")
                Spacer()
                if let looked = entry.feed?.looked { Text(looked.date.clock) }
            }
            .font(.manrope(12.5, .semibold)).foregroundStyle(look.muted).lineLimit(1)
            if let card = first, let answer = card.shownAnswer {
                found(answer, card, look)
            } else {
                big(first, look)
            }
            ForEach(cards.filter { $0.id != first?.id }.prefix(first?.shownAnswer == nil ? 3 : 2)) { row($0, look) }
        }
        .padding(EdgeInsets(top: 15, leading: 16, bottom: 9, trailing: 16))
        .foregroundStyle(look.text)
        .dynamicTypeSize(.large)
        .buttonStyle(.plain)
    }

    private func big(_ card: AssistantCard?, _ look: AssistantLook) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(card?.headline ?? entry.empty)
                .font(.manrope(entry.feed == nil ? 17 : 29, .bold)).foregroundStyle(look.headline).lineLimit(entry.feed == nil ? 5 : 2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                if let card, card.state == .open, let button = card.buttons.first { press(button, card, look, main: true) }
                Link(destination: AssistantLink.talk) { AssistantPill(label: "Talk", look: look, main: card?.buttons.isEmpty ?? true) }
            }
            .padding(.trailing, 92)
            .padding(.bottom, 13)
        }
        .padding(.top, 3)
        .overlay(alignment: .bottomTrailing) { WidgetCreature(face: entry.feed?.face(at: entry.date) ?? .sleep, square: 6) }
    }

    private func found(_ answer: AssistantAnswer, _ card: AssistantCard, _ look: AssistantLook) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if answer.rows.isEmpty {
                Text(answer.text).font(.manrope(17, .semibold)).lineLimit(5).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(answer.rows.prefix(3).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 10) {
                            lines(row.title, row.detail ?? "", look)
                            if let add = row.add { press(add, card, look, main: true, icon: true, title: row.title) }
                        }
                        .frame(height: 42)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                ForEach(answer.buttons.prefix(1)) { press($0, card, look, main: true) }
                Link(destination: AssistantLink.talk) { AssistantPill(label: "Talk", look: look, main: answer.buttons.isEmpty && answer.rows.isEmpty) }
            }
            .padding(.trailing, 92)
            .padding(.bottom, 13)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .bottomLeading)
        }
        .padding(.top, 7)
        .overlay(alignment: .bottomTrailing) { WidgetCreature(face: .report, square: 6) }
    }

    private func row(_ card: AssistantCard, _ look: AssistantLook) -> some View {
        HStack(spacing: 10) {
            lines(card.title, card.detail, look)
            if let button = card.buttons.first { press(button, card, look) }
        }
        .frame(height: 52)
        .overlay(alignment: .top) { look.line.frame(height: 1) }
    }

    private func lines(_ title: String, _ detail: String, _ look: AssistantLook) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.manrope(14.5, .semibold)).minimumScaleFactor(0.8)
            if !detail.isEmpty { Text(detail).font(.manrope(12.5)).foregroundStyle(look.muted) }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func press(_ button: AssistantButton, _ card: AssistantCard, _ look: AssistantLook, main: Bool = false, icon: Bool = false, title: String = "") -> some View {
        Button(intent: PressAssistant(card: card.id, button: button)) {
            if icon {
                Image(systemName: button.isDone ? "checkmark" : "plus").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(button.isDone ? look.text : look.mainText)
                    .frame(width: 32, height: 32).background(button.isDone ? look.other : look.main, in: .circle)
            } else {
                AssistantPill(label: button.isDone ? "Undo" : button.label, look: look, main: main, height: main ? 34 : 31, size: main ? 14 : 13)
            }
        }
        .fixedSize()
        .accessibilityLabel((button.isDone ? "Undo " : icon ? "Add " : "") + (icon ? title : button.label))
    }
}

struct AssistantSmallView: View {
    var entry: AssistantEntry

    var body: some View {
        let look = (entry.feed?.style ?? .black).look
        let card = entry.feed?.featured(at: entry.date)
        VStack(alignment: .leading, spacing: 3) {
            if let card { Text(card.heading).font(.manrope(12.5, .semibold)).foregroundStyle(look.muted).lineLimit(1).minimumScaleFactor(0.8) }
            Text(card?.headline ?? entry.empty)
                .font(.manrope(entry.feed == nil ? 13 : 21, .bold)).foregroundStyle(look.headline).lineLimit(entry.feed == nil ? 5 : 3).minimumScaleFactor(0.65)
            Spacer(minLength: 0)
            if let card, card.shownAnswer == nil { Text(card.detail).font(.manrope(12)).foregroundStyle(look.muted).lineLimit(3).minimumScaleFactor(0.85).padding(.trailing, 62) }
        }
        .foregroundStyle(look.text)
        .dynamicTypeSize(.large)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) { WidgetCreature(face: entry.feed?.face(at: entry.date) ?? .sleep, square: 4).padding(.trailing, 13) }
    }
}

struct AssistantTalkView: View {
    @Environment(\.widgetFamily) private var family
    var entry: AssistantEntry

    var body: some View {
        if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 3) {
                    Creature(square: 2.5, oneColour: true)
                    Text("Talk").font(.manrope(11, .bold))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Talk to the assistant")
        } else {
            let look = (entry.feed?.style ?? .black).look
            Text("Talk").font(.manrope(21, .bold)).foregroundStyle(look.headline).padding(15)
                .dynamicTypeSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .bottom) { WidgetCreature(face: entry.feed?.face(at: entry.date) ?? .watch, square: 8) }
        }
    }
}

// MARK: Lock Screen

struct AssistantLineWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "assistantLine", intent: AssistantWidgetSettings.self, provider: AssistantProvider()) { entry in
            AssistantLineView(entry: entry).containerBackground(.clear, for: .widget).widgetURL(AssistantLink.talk)
        }
        .configurationDisplayName("Assistant, one line")
        .description("What matters now, on the Lock Screen.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct AssistantLineView: View {
    var entry: AssistantEntry

    var body: some View {
        let card = entry.feed?.featured(at: entry.date)
        VStack(alignment: .leading, spacing: 1) {
            if let card, entry.hidesNames {
                Text(card.state == .working ? "Looking" : "He has something for you").font(.manrope(14, .bold)).lineLimit(2).widgetAccentable()
            } else if let card {
                Text(card.headline).font(.manrope(14, .bold)).lineLimit(2).minimumScaleFactor(0.85).widgetAccentable()
                Text(card.detail.isEmpty ? card.label : card.detail).font(.manrope(13)).lineLimit(1)
            } else {
                Text(entry.feed == nil ? "Assistant" : "Nothing right now").font(.manrope(14, .bold)).widgetAccentable()
                if entry.feed == nil { Text("Not answering yet").font(.manrope(13)) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct AssistantControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "assistantTalkButton") {
            ControlWidgetButton(action: TalkToAssistant()) { Label("Talk", image: "Creature") }
        }
        .displayName("Talk to the assistant")
        .description("Opens the assistant, listening.")
    }
}
