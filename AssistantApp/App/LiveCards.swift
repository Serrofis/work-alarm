import ActivityKit
import SwiftUI

/// Keeps the one live card on the Lock Screen matched to what he says.
@MainActor
final class LiveCards {
    static let shared = LiveCards()

    private(set) var problem: String?
    private var running: Task<Void, Never>?
    /// The newest card, which iOS lists only a moment after it was added.
    private var newest: Activity<LiveCardAttributes>?

    /// One after another, so that two changes can't make two cards.
    /// - Parameters:
    ///   - appears: a card may be added. Otherwise one that was swiped away stays away.
    ///   - again: sends what the card should already say, because iOS can lose a change that comes right after another.
    func update(appears: Bool = false, again: Bool = false) async {
        let previous = running
        let task = Task {
            await previous?.value
            await match(appears: appears, again: again)
        }
        running = task
        await task.value
    }

    private func match(appears: Bool, again: Bool) async {
        let all = Activity<LiveCardAttributes>.activities
        let live = all.filter { $0.activityState == .active || $0.activityState == .stale }
        if let state = newest?.activityState, state == .ended || state == .dismissed { newest = nil }
        let current = newest ?? live.max { $0.attributes.opens < $1.attributes.opens }
        let assistant = Assistant.shared
        guard assistant.showsLiveCard, assistant.connection != nil else {
            newest = nil
            for card in all { await card.end(nil, dismissalPolicy: .immediate) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return problem = "Live cards are off for Assistant in the iPhone's Settings." }
        problem = nil
        let card = assistant.liveCard
        let content = ActivityContent(state: card, staleDate: card.changes, relevanceScore: 50)
        // A fresh card every few hours, because iOS stops updating one after eight.
        if appears, current.map({ $0.attributes.opens < .now.addingTimeInterval(-4 * 3600) }) ?? true {
            do {
                let new = try Activity.request(attributes: LiveCardAttributes(opens: .now), content: content, pushType: nil)
                newest = new
                for old in all where old.id != new.id { await old.end(nil, dismissalPolicy: .immediate) }
                return
            } catch ActivityAuthorizationError.visibility {
                // In the background. The next time the app opens, it is added.
            } catch {
                problem = "The live card couldn't be set. \(error.localizedDescription)"
            }
        }
        if let current, again || current.content.state != card { await current.update(content) }
    }
}
