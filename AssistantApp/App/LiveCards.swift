import ActivityKit
import SwiftUI

/// Keeps the one live card on the Lock Screen matched to what he says.
@MainActor
final class LiveCards {
    static let shared = LiveCards()

    private(set) var problem: String?
    private var running: Task<Void, Never>?

    /// One after another, so that two changes can't make two cards.
    /// - Parameter appears: a card may be added. Otherwise one that was swiped away stays away.
    func update(appears: Bool = false) async {
        let previous = running
        let task = Task {
            await previous?.value
            await match(appears: appears)
        }
        running = task
        await task.value
    }

    private func match(appears: Bool) async {
        let all = Activity<LiveCardAttributes>.activities
        let live = all.filter { $0.activityState == .active || $0.activityState == .stale }
        let current = live.max { $0.attributes.opens < $1.attributes.opens }
        let assistant = Assistant.shared
        guard assistant.showsLiveCard, assistant.connection != nil else {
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
                for old in all where old.id != new.id { await old.end(nil, dismissalPolicy: .immediate) }
                return
            } catch ActivityAuthorizationError.visibility {
                // In the background. The next time the app opens, it is added.
            } catch {
                problem = "The live card couldn't be set. \(error.localizedDescription)"
            }
        }
        if let current, current.content.state != card { await current.update(content) }
    }
}
