import ActivityKit
import Foundation

/// Keeps the live cards, waiting and showing, matched to the calendar.
@MainActor
enum LiveCards {
    /// Cards that were asked for, by when they end. One of these that is gone was swiped away, so it stays away.
    private static var handled: [String: Date] {
        get { UserDefaults.standard.dictionary(forKey: "liveCards") as? [String: Date] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "liveCards") }
    }

    private static func key(_ card: EventCard) -> String { "\(card.id)@\(Int(card.start.timeIntervalSince1970))" }

    private static func attributes(_ card: EventCard) -> LiveCardAttributes {
        LiveCardAttributes(id: key(card), opens: card.opens, alert: card.title + " at " + card.start.clock)
    }

    /// Whether the card on the iPhone can be kept. Once both have appeared, the time and wording of the alert no longer matter.
    private static func fits(_ old: LiveCardAttributes, _ new: LiveCardAttributes, now: Date) -> Bool {
        old.id == new.id && (old.opens <= now && new.opens <= now || old.opens == new.opens && old.alert == new.alert)
    }

    /// For cards and timers started by hand: when iOS has no place left, the last of the waiting cards goes.
    /// It comes back with a later sync, once there is a place again.
    static func makeRoom() async {
        let mine = Activity<LiveCardAttributes>.activities.filter { [.active, .stale, .pending].contains($0.activityState) }
        let others = Timers.shared.running.count + (ListCards.isShowing ? 1 : 0) + (Shopping.shared.isShowing ? 1 : 0)
        guard mine.count + others >= CardPlanner.limit,
              let last = mine.filter({ $0.activityState == .pending }).max(by: { $0.attributes.opens < $1.attributes.opens }) else { return }
        await last.end(nil, dismissalPolicy: .immediate)
    }

    /// Returns what went wrong, if anything. iOS only takes new cards while the app is open or a shortcut runs it.
    static func apply(_ cards: [EventCard], now: Date = .now) async -> String? {
        let current = Activity<LiveCardAttributes>.activities.filter { $0.activityState != .dismissed && $0.activityState != .ended }
        var kept: [String: Activity<LiveCardAttributes>] = [:]
        for activity in current {
            if kept[activity.attributes.id] == nil, cards.contains(where: { fits(activity.attributes, attributes($0), now: now) }) {
                kept[activity.attributes.id] = activity
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        // Cards iOS itself ended after eight hours can stay on the Lock Screen past the event.
        for activity in Activity<LiveCardAttributes>.activities where activity.activityState == .ended && activity.content.state.end <= now {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        handled = handled.filter { $0.value > now }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return cards.isEmpty ? nil : "Live cards are off for Work Alarm in the iPhone's Settings."
        }
        for card in cards {
            let new = attributes(card)
            // From the start on the card counts to the end.
            let content = ActivityContent(state: card, staleDate: card.start, relevanceScore: card.kind == .shift ? 100 : 50)
            if let activity = kept[new.id] {
                if activity.content.state != card { await activity.update(content) }
                continue
            }
            if card.opens <= now && handled[new.id] != nil { continue }
            do {
                if card.opens > now {
                    _ = try Activity.request(attributes: new, content: content, pushType: nil, style: .standard,
                                             alertConfiguration: AlertConfiguration(title: "\(new.alert)", body: "The countdown is on your Lock Screen.", sound: .default),
                                             start: card.opens)
                } else {
                    _ = try Activity.request(attributes: new, content: content, pushType: nil)
                }
                handled[new.id] = card.end
            } catch ActivityAuthorizationError.visibility {
                return nil   // In the background. The next time the app opens, they are added.
            } catch ActivityAuthorizationError.targetMaximumExceeded, ActivityAuthorizationError.globalMaximumExceeded {
                return nil   // The soonest are in; the rest follow as these finish.
            } catch {
                return "The live card couldn't be set. \(error.localizedDescription)"
            }
        }
        return nil
    }
}
