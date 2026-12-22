import ComposableArchitecture
import Foundation

@Reducer
struct MenuBarOverflowFeature {
    enum Outcome: Equatable {
        case dismissed
        case selected(MenuBarRowItem)
        case menuRequested(MenuBarRowItem)
        case expanded
    }

    @ObservableState
    struct State: Equatable {
        var presented = false
        var items: [MenuBarRowItem] = []
        var session: UUID?
        var outcome: Outcome?
        var savedOrder: [MenuBarLayoutID] = []
        var editing = false

        var orderedItems: [MenuBarRowItem] { MenuBarRowLayout.ordered(items, saved: savedOrder) }
        var canReset: Bool { !savedOrder.isEmpty }
        var canEdit: Bool { canReset || MenuBarRowLayout.canEdit(items) }

        mutating func finish(_ result: Outcome) {
            guard presented else { return }
            presented = false
            outcome = result
        }
    }

    enum Action {
        case open(UUID, [MenuBarRowItem], saved: [MenuBarLayoutID] = [])
        case select(MenuBarRowItem)
        case showMenu(MenuBarRowItem)
        case beginEditing
        case finishEditing
        case move(MenuBarRowItem, Int)
        case resetLayout
        case expand
        case dismiss
        case end(UUID)
    }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .open(session, items, saved):
                state = State(presented: true, items: items, session: session, savedOrder: saved)
            case let .end(session):
                guard session == state.session else { return .none }
                state = State()
            case let .select(item):
                guard !state.editing, state.items.contains(item) else { return .none }
                state.finish(.selected(item))
            case let .showMenu(item):
                guard !state.editing, state.items.contains(item) else { return .none }
                state.finish(.menuRequested(item))
            case .beginEditing:
                guard state.presented, state.canEdit else { return .none }
                state.editing = true
            case .finishEditing:
                state.editing = false
            case let .move(item, direction):
                guard state.presented, state.editing, let order = MenuBarRowLayout.move(
                    item, direction: direction, in: state.items, saved: state.savedOrder
                ) else { return .none }
                state.savedOrder = order
            case .resetLayout:
                guard state.presented, state.editing else { return .none }
                state.savedOrder = []
            case .expand:
                state.finish(.expanded)
            case .dismiss:
                state.finish(.dismissed)
            }
            return .none
        }
    }
}
