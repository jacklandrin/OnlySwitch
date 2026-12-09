import ComposableArchitecture
import OnlyControl
import SwiftUI

/// A switch, button, Shortcut or Evolution tile. Taps follow the dashboard reducer path.
struct ControlModuleContent: View {
    let store: StoreOf<OnlyControlReducer>
    let id: String
    let size: OnlyControlModuleSize
    @State private var isShowingDetail = false

    var body: some View {
        WithPerceptionTracking {
            if let item = store.dashboard.items[id: id] {
                ControlTileView(
                    viewState: item,
                    size: size,
                    onActivate: { activate(item) },
                    onCopySubtitle: item.copyableSubtitle ? { store.send(.dashboardAction(.copySubtitle(item.id))) } : nil
                )
                .opacity(item.opacity)
                .popover(isPresented: $isShowingDetail) {
                    AuthenticatorControlPopover { isShowingDetail = false }
                }
            }
        }
    }

    private func activate(_ item: ControlItemViewState) {
        switch item.interaction {
        case .performControl:
            store.send(.dashboardAction(.onTapItem(item.id)))
            store.send(.dashboardAction(.didTapItem(item.id)))
        case .presentDetail:
            isShowingDetail = true
        }
    }
}
