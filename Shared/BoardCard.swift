import ActivityKit
import SwiftUI
import WidgetKit

struct BoardAttributes: ActivityAttributes, Equatable {
    typealias ContentState = Board

    var id: String
    var opens: Date
    /// What the iPhone says when the card appears by itself, fixed when it is scheduled.
    var alert: String
}

struct BoardCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BoardAttributes.self) { context in
            BoardView(board: context.state, changed: context.isStale)
                .activityBackgroundTint(.clear)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let parts = context.state.parts(at: context.state.now(changed: context.isStale))
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { BoardView(board: context.state, changed: context.isStale) }
            } compactLeading: {
                symbol(parts.first)
            } compactTrailing: {
                Text(parts.count > 1 ? "+\(parts.count - 1)" : "")
            } minimal: {
                symbol(parts.first)
            }
        }
    }

    @ViewBuilder private func symbol(_ part: Board.Part?) -> some View {
        if case let .assistant(spot) = part {
            Creature(face: spot.face, square: 1.5)
        } else if let part {
            CardIconView(icon: part.icon, size: 22).foregroundStyle(part.colors.accent)
        }
    }
}

extension Board {
    /// A waiting card is drawn before it appears, and one that iOS redraws has reached its next change.
    func now(changed: Bool) -> Date { max(.now, from, changed ? changes ?? from : from) }
}

extension Board.Part {
    var colors: CardColors {
        switch self {
        case let .event(card): card.colors
        case .timer: .timer
        case .shopping: .shopping
        case .tasks: .tasks
        case .assistant: .work   // Only for the types: he brings his own colours.
        }
    }
    var icon: CardIcon {
        switch self {
        case let .event(card): card.icon
        case let .timer(timer): .timer(timer.name)
        case .shopping: .cart
        case .tasks: .tasks
        case .assistant: .tasks
        }
    }
}

/// One thing fills the card. Several each get a block in their own colour, one above the other.
struct BoardView: View {
    var board: Board
    var changed = false

    private static let height: CGFloat = 158, gap: CGFloat = 4

    var body: some View {
        let now = board.now(changed: changed)
        let parts = board.parts(at: now)
        if let spot = board.assistant(at: now) {
            withAssistant(spot, parts.dropLast(), now)
        } else if parts.count > 1 {
            let height = (Self.height - Self.gap * CGFloat(parts.count - 1)) / CGFloat(parts.count)
            VStack(spacing: Self.gap) {
                ForEach(parts) { part in
                    framed(part, now, height)
                }
            }
            .dynamicTypeSize(.large)
        } else if let part = parts.first {
            switch part {
            case let .event(card): EventCardView(card: card, now: now)
            case let .timer(timer): TimerCardView(timer: timer, now: now)
            case let .shopping(list): ShoppingCardView(list: list)
            case let .tasks(list): TasksCardView(list: list)
            case .assistant: EmptyView()   // Handled above.
            }
        } else {
            Text("All done for now").font(.manrope(17, .bold)).frame(maxWidth: .infinity).card(.work)
        }
    }

    /// The others share what he leaves of the 160 points.
    private func withAssistant(_ spot: AssistantSpot, _ others: ArraySlice<Board.Part>, _ now: Date) -> some View {
        let count = CGFloat(others.count)
        let his: CGFloat = spot.card.shownAnswer != nil ? 118 : [94, 94, 76, 37][min(others.count, 3)]
        return VStack(spacing: Self.gap) {
            ForEach(others) { framed($0, now, (160 - his - Self.gap * count) / count) }
            AssistantBlock(spot: spot, height: his)
        }
        .dynamicTypeSize(.large)
    }

    private func framed(_ part: Board.Part, _ now: Date, _ height: CGFloat) -> some View {
        block(part, now, height)
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(part.colors.gradient, in: .rect(cornerRadius: min(20, height * 0.36)))
    }

    @ViewBuilder private func block(_ part: Board.Part, _ now: Date, _ height: CGFloat) -> some View {
        switch part {
        case let .event(card): EventBlock(card: card, now: now, height: height)
        case let .timer(timer): TimerBlock(timer: timer, now: now, height: height)
        case let .shopping(list): ListBlock(list: list, icon: .cart, colors: .shopping, height: height) { TickShopping(id: $0) }
        case let .tasks(list): ListBlock(list: list, icon: .tasks, colors: .tasks, height: height) { ToggleTask(taskID: $0) }
        case .assistant: EmptyView()
        }
    }
}
