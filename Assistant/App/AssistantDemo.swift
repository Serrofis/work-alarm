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
        let work = EventCard(id: "w", kind: .shift, title: "Work", start: now.addingTimeInterval(-19_080), end: now.addingTimeInterval(11_520), opens: now.addingTimeInterval(-20_880), before: [])
        let laundry = BoardTimer(id: UUID(), name: "Laundry", started: now.addingTimeInterval(-1300), rings: now.addingTimeInterval(2300))
        let feeds = [AssistantFeed.demo, .answered].map { feed in var feed = feed; feed.style = style; return feed }
        let spots = feeds.map { AssistantSpot(card: $0.cards[0].trimmed, style: style) }
        let boards = [Board(from: now, events: [work], assistant: spots[0]), Board(from: now, events: [work], assistant: spots[1]), Board(from: now, events: [work], timers: [laundry], assistant: spots[0]),
                      Board(from: now, events: [work], timers: [laundry], shopping: BoardList(items: [.init(id: "Milk", title: "Milk"), .init(id: "Bread", title: "Bread")], left: 2), assistant: spots[0])]
        VStack(spacing: 14) {
            ForEach(boards, id: \.self) { BoardView(board: $0).clipShape(.rect(cornerRadius: 24)).frame(width: 347) }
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
        .scaleEffect(0.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x31485A))
    }
}
#endif
