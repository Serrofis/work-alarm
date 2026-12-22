import ActivityKit
import Foundation

/// The card with today's tasks.
@MainActor
enum ListCards {
    private static var showing: [Activity<ListCardAttributes>] { Activity<ListCardAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale } }
    static var isShowing: Bool { !showing.isEmpty }

    private static func state(_ snapshot: Snapshot, dueOnly: Bool) -> ListCardAttributes.ContentState {
        let tasks = snapshot.cardTasks(dueOnly: dueOnly, now: .now, .current)
        return .init(items: tasks.prefix(ListCardAttributes.rows).map { .init(id: $0.id, title: $0.title) }, left: tasks.count, theme: snapshot.theme)
    }

    /// Today's and late tasks, or all of them when nothing is due.
    static func showTasks(_ snapshot: Snapshot) async throws {
        await hide()
        let dueOnly = !snapshot.cardTasks(dueOnly: true, now: .now, .current).isEmpty
        let state = state(snapshot, dueOnly: dueOnly)
        guard state.left > 0 else { return }
        await LiveCards.makeRoom()
        _ = try Activity.request(attributes: ListCardAttributes(title: dueOnly ? "Due today" : "Tasks", dueOnly: dueOnly), content: .init(state: state, staleDate: nil, relevanceScore: 150))
    }

    static func hide() async {
        for activity in showing { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    /// After any change to the tasks. The card goes when everything on it is done.
    static func refresh(_ snapshot: Snapshot) async {
        for activity in showing {
            let state = state(snapshot, dueOnly: activity.attributes.dueOnly)
            if state.left == 0 {
                await activity.end(nil, dismissalPolicy: .immediate)
            } else if state != activity.content.state {
                await activity.update(.init(state: state, staleDate: nil, relevanceScore: 150))
            }
        }
    }
}
