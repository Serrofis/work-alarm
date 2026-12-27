import ActivityKit
import SwiftUI

/// Keeps the one live card on the Lock Screen, and those waiting for later days, matched to everything that goes on it.
@MainActor
final class Boards: ObservableObject {
    static let shared = Boards()

    @Published private(set) var tasksPinned: Bool { didSet { defaults.set(tasksPinned, forKey: "tasksPinned") } }
    @Published private(set) var shoppingPinned: Bool { didSet { defaults.set(shoppingPinned, forKey: "shoppingPinned") } }

    private let defaults = UserDefaults.standard
    private var running: Task<String?, Never>?
    private var tidied = false

    /// When the cards that were asked for appear. One of these that is due but gone was swiped away.
    private var expected: [Date] {
        get { defaults.array(forKey: "boards") as? [Date] ?? [] }
        set { defaults.set(newValue, forKey: "boards") }
    }
    /// What was on a card that was swiped away stays away.
    private var swiped: Date {
        get { defaults.object(forKey: "boardSwiped") as? Date ?? .distantPast }
        set { defaults.set(newValue, forKey: "boardSwiped") }
    }

    private init() {
        tasksPinned = defaults.bool(forKey: "tasksPinned")
        shoppingPinned = defaults.bool(forKey: "shoppingPinned")
    }

    func pinTasks(_ on: Bool) async { report(await update(byHand: on) { $0.tasksPinned = on }) }
    func pinShopping(_ on: Bool) async { report(await update(byHand: on) { $0.shoppingPinned = on }) }
    private func report(_ problem: String?) { if let problem { Store.shared.show(HubError.answer(problem)) } }

    /// Returns what went wrong, if anything. One after another, so that two changes can't make two cards.
    /// - Parameters:
    ///   - byHand: something was just pinned or started, so the card comes back even if it was swiped away.
    ///   - ticked: the thing to buy that was just ticked, which stays so that it can be unticked.
    @discardableResult
    func update(byHand: Bool = false, ticked: String? = nil, _ change: @escaping (Boards) -> Void = { _ in }) async -> String? {
        let previous = running
        let task = Task {
            _ = await previous?.value
            return await match(byHand: byHand, ticked: ticked, change)
        }
        running = task
        return await task.value
    }

    private func match(byHand: Bool, ticked: String?, _ change: (Boards) -> Void) async -> String? {
        let now = Date.now
        await endOldCards()
        Timers.shared.tidy()
        let all = Activity<BoardAttributes>.activities
        let ended = all.filter { $0.activityState == .ended }
        let live = all.filter { $0.activityState == .active || $0.activityState == .stale }
        let current = live.max { $0.attributes.opens < $1.attributes.opens }
        if current == nil, ended.isEmpty, expected.contains(where: { $0 <= now }) {
            swiped = now
            tasksPinned = false
            shoppingPinned = false
            Assistant.shared.cardWasSwipedAway()
        }
        change(self)

        let cards = Store.shared.cards
        let tasks = tasksPinned ? tasksList : nil
        let shopping = shoppingPinned ? shoppingList(after: current?.content.state.shopping?.items ?? [], ticked) : nil
        if tasksPinned && tasks == nil { tasksPinned = false }
        if shoppingPinned && shopping == nil { shoppingPinned = false }
        let timers = Timers.shared.running
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return cards.isEmpty && !byHand ? nil : "Live cards are off for Work Alarm in the iPhone's Settings."
        }

        let assistant = Assistant.shared.spot
        let hasMore = tasks != nil || shopping != nil || assistant != nil || !timers.isEmpty
        let wanted = current != nil || !ended.isEmpty ? hasMore || cards.contains { $0.opens <= now }
            : hasMore && byHand || cards.contains { $0.opens <= now && $0.opens > swiped }
        // A fresh card every few hours, because iOS stops updating one after eight. Only while the app is open.
        let renews = current.map { $0.attributes.opens < now.addingTimeInterval(-4 * 3600) } ?? true
        let start = renews ? now : current!.attributes.opens
        var groups = BoardPlanner.groups(cards.filter { wanted || $0.opens > now }, from: wanted ? start : nil)

        var problem: String?
        var shown: [Date] = []
        if wanted {
            let first = groups.removeFirst()
            var board = Board(from: start, events: Array(first.prefix(Board.room + 1)), timers: Array(timers.prefix(Board.room)), tasks: tasks, shopping: shopping, assistant: assistant)
            board.changes = board.nextChange(after: now)
            board = board.fitted()
            var kept: String?
            if renews {
                do {
                    kept = try Activity.request(attributes: BoardAttributes(id: "now", opens: now, alert: ""), content: content(board), pushType: nil).id
                    shown = [now]
                } catch ActivityAuthorizationError.visibility {
                    // In the background. The next time the app opens, it is added.
                } catch {
                    problem = "The live card couldn't be set. \(error.localizedDescription)"
                }
            }
            if kept == nil, let current {
                if current.content.state != board { await current.update(content(board)) }
                kept = current.id
                shown = [current.attributes.opens]
            }
            if kept != nil { for card in live + ended where card.id != kept { await card.end(nil, dismissalPolicy: .immediate) } }
        } else {
            for card in live + ended { await card.end(nil, dismissalPolicy: .immediate) }
        }

        // The cards for later appear by themselves.
        let waiting = groups.prefix(2).map { events in
            var board = Board(from: events[0].opens, events: Array(events.prefix(Board.room + 1)))
            board.changes = board.nextChange(after: board.from)
            board = board.fitted()
            return (BoardAttributes(id: events[0].id, opens: board.from, alert: events[0].title + " at " + events[0].start.clock), board)
        }
        let pending = all.filter { $0.activityState == .pending }
        for card in pending where !waiting.contains(where: { $0.0 == card.attributes }) { await card.end(nil, dismissalPolicy: .immediate) }
        for (attributes, board) in waiting {
            if let card = pending.first(where: { $0.attributes == attributes }) {
                if card.content.state != board { await card.update(content(board)) }
            } else {
                do {
                    _ = try Activity.request(attributes: attributes, content: content(board), pushType: nil, style: .standard,
                                             alertConfiguration: AlertConfiguration(title: "\(attributes.alert)", body: "The countdown is on your Lock Screen.", sound: .default),
                                             start: attributes.opens)
                } catch ActivityAuthorizationError.visibility {
                    break
                } catch ActivityAuthorizationError.targetMaximumExceeded, ActivityAuthorizationError.globalMaximumExceeded {
                    break
                } catch {
                    problem = "The live card couldn't be set. \(error.localizedDescription)"
                    break
                }
            }
            shown.append(attributes.opens)
        }
        expected = shown
        return problem
    }

    /// The content counts as stale from the next change on, and iOS draws it again then.
    private func content(_ board: Board) -> ActivityContent<Board> { ActivityContent(state: board, staleDate: board.changes, relevanceScore: 100) }

    /// Today's and late tasks, or all of them when nothing is due. Nil when everything is done.
    private var tasksList: BoardList? {
        let snapshot = Store.shared.snapshot
        let due = snapshot.cardTasks(dueOnly: true, now: .now, .current)
        let tasks = due.isEmpty ? snapshot.cardTasks(dueOnly: false, now: .now, .current) : due
        return tasks.isEmpty ? nil : BoardList(items: tasks.prefix(4).map { .init(id: $0.id, title: String($0.title.prefix(60))) }, left: tasks.count, dueOnly: !due.isEmpty)
    }

    /// Stays when all is ticked, so that the last tick can be taken back, until the next update.
    private func shoppingList(after shown: [BoardList.Item], _ ticked: String?) -> BoardList? {
        let list = Shopping.shared.list
        guard list.left > 0 || ticked != nil else { return nil }
        return BoardList(items: list.rows(after: shown.map(\.id), ticked: ticked ?? shown.last(where: \.done)?.id, limit: 6).map { .init(id: $0.id, title: String($0.title.prefix(60)), done: $0.done) }, left: list.left)
    }

    /// The separate cards of versions 2.4 and 2.5, which would pile up with the new one.
    private func endOldCards() async {
        guard !tidied else { return }
        tidied = true
        for card in Activity<LiveCardAttributes>.activities { await card.end(nil, dismissalPolicy: .immediate) }
        for card in Activity<ListCardAttributes>.activities { await card.end(nil, dismissalPolicy: .immediate) }
        for card in Activity<ShoppingCardAttributes>.activities { await card.end(nil, dismissalPolicy: .immediate) }
    }
}

private struct LiveCardAttributes: ActivityAttributes {
    typealias ContentState = EventCard
    var id: String
    var opens: Date
    var alert: String
}

private struct ListCardAttributes: ActivityAttributes {
    typealias ContentState = BoardList
    var title: String
    var dueOnly: Bool
}

private struct ShoppingCardAttributes: ActivityAttributes {
    typealias ContentState = BoardList
}
