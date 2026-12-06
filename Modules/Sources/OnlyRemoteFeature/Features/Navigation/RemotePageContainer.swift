import ComposableArchitecture
import SwiftUI

/// Shows the selected page and slides between pages vertically.
struct RemotePageContainer: View {
    let store: StoreOf<RemoteAppFeature>

    @State private var displayedPage: RemoteAppPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(store: StoreOf<RemoteAppFeature>) {
        self.store = store
        _displayedPage = State(initialValue: store.selectedPage)
    }

    var body: some View {
        ZStack {
            RemotePageContent(store: store, page: displayedPage)
                .id(displayedPage)
                .transition(transition)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        // A removed view animates out with the transition from its last render. The reducer
        // updates `pageTransitionDirection` together with `selectedPage`, so the outgoing page
        // is re-rendered with the new direction before this `onChange` swaps `displayedPage`.
        .onChange(of: store.selectedPage) { _, page in
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35)) {
                displayedPage = page
            }
        }
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        switch store.pageTransitionDirection {
        case .forward:
            return .asymmetric(
                insertion: .move(edge: .bottom).combined(with: .opacity),
                removal: .move(edge: .top).combined(with: .opacity)
            )
        case .backward:
            return .asymmetric(
                insertion: .move(edge: .top).combined(with: .opacity),
                removal: .move(edge: .bottom).combined(with: .opacity)
            )
        }
    }
}
