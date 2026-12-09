import ComposableArchitecture
import OnlyControl
import SwiftUI

/// The Controls tab: header, then the module grid. The gallery is shown by `OnlyControlView` while editing.
struct OnlyControlControlsPage: View {
    let store: StoreOf<OnlyControlReducer>

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 16) {
                OnlyControlHeaderView(store: store)
                OnlyControlModuleGrid(store: store.scope(state: \.layout, action: \.layout)) { module in
                    OnlyControlModuleContent(module: module, store: store)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
    }
}
