#if DEBUG
import SwiftUI

// Made-up data and pages for screenshots.

extension AssistantFeed {
    static var demo: AssistantFeed {
        var feed = sample
        feed.cards[0].at = .now
        feed.cards[0].why = "You are both free tonight and it stays dry."
        return feed
    }
    /// The same with an answer on the first card.
    static var answered: AssistantFeed {
        var feed = sample
        feed.cards[0].state = .answered
        feed.cards[0].answer = AssistantAnswer(label: "Tonight, two that fit", rows: [
            .init(title: "The film you both saved", detail: "1 h 52", add: AssistantButton(id: "a", kind: "event", label: "Add")),
            .init(title: "Walk by the sea", detail: "14°, calm", add: AssistantButton(id: "b", kind: "event", label: "Add", done: true)),
        ])
        return feed
    }
}

extension AssistantMessage {
    static var demo: [AssistantMessage] {
        func his(_ text: String, _ buttons: [AssistantButton] = [], _ sources: [String] = []) -> AssistantMessage {
            var message = AssistantMessage(mine: "", at: .now)
            message.mine = false
            message.answer = AssistantAnswer(text: text, buttons: buttons, sources: sources)
            return message
        }
        return [
            AssistantMessage(mine: "remind me to call the bank when I'm off", at: .now),
            his("Your next day off is Thursday 31 December. I can add it for then.", [AssistantButton(id: "t", kind: "task", label: "Add reminder")]),
            AssistantMessage(mine: "is there a metro strike?", at: .now),
            his("I couldn't find one announced for this week.", [], ["https://example.com/news"]),
        ]
    }
}

extension AssistantAbout {
    static var demo: AssistantAbout {
        var about = AssistantAbout()
        about.tell = ["Your music", "Films", "Days off together"]
        about.never = ["Football"]
        about.read = ["calendar": true, "weather": true, "sleep": true, "media": true, "news": true, "box": true]
        return about
    }
}

/// The live card and the widgets, as big as on the iPhone 12 mini.
struct AssistantGallery: View {
    var style: AssistantStyle

    var body: some View {
        let now = Date.now
        let feeds = [AssistantFeed.demo, .answered].map { feed in var feed = feed; feed.style = style; return feed }
        let things = feeds.map { $0.cards[0] }
        let reply = LiveCard.Reply(asked: "how long do I boil an egg?", text: "Six minutes for a soft yolk, nine for a firm one. Start counting when the water boils again.", at: now)
        let train = AssistantCard(id: "train", at: now, title: "Train", buttons: [AssistantButton(id: "x", kind: "dismiss", label: "Done")], pinned: true, countTo: now.addingTimeInterval(2520))
        let parking = AssistantCard(id: "car", at: now, title: "Parking B12", detail: "Level 2, near the lift", buttons: [AssistantButton(id: "y", kind: "dismiss", label: "Done")], pinned: true)
        let cards = [LiveCard(style: style, now: now), LiveCard(style: style, asked: "how long do I boil an egg?", askedAt: now, now: now), LiveCard(style: style, reply: reply, things: [parking], now: now),
                     LiveCard(style: style, things: [train, parking], now: now), LiveCard(style: style, things: [things[0], train], now: now), LiveCard(style: style, things: [things[1], parking], now: now)]
        VStack(spacing: 14) {
            LazyVGrid(columns: [GridItem(.fixed(347)), GridItem(.fixed(347))], spacing: 14) {
                ForEach(cards, id: \.self) { LiveCardView(card: $0).clipShape(.rect(cornerRadius: 24)).frame(width: 347) }
            }
            HStack(spacing: 14) {
                ForEach(feeds.indices, id: \.self) { index in
                    AssistantWidgetView(entry: AssistantEntry(date: now, feed: feeds[index])).frame(width: 329, height: 345).background(style.look.gradient).clipShape(.rect(cornerRadius: 22))
                }
            }
            HStack(spacing: 14) {
                AssistantSmallView(entry: AssistantEntry(date: now, feed: feeds[0])).frame(width: 155, height: 155).background(style.look.gradient).clipShape(.rect(cornerRadius: 22))
                AssistantTalkView(entry: AssistantEntry(date: now, feed: feeds[0])).frame(width: 155, height: 155).background(style.look.gradient).clipShape(.rect(cornerRadius: 22))
                AssistantLineView(entry: AssistantEntry(date: now, feed: feeds[0])).frame(width: 150, height: 66)
                Creature(square: 4, oneColour: true).foregroundStyle(.white)
            }
        }
        .fixedSize()
        .scaleEffect(0.54)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x31485A))
    }
}
#endif
