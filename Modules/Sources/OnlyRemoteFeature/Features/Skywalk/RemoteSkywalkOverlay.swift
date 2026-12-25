import ComposableArchitecture
import SwiftUI

/// What floats above every page. Only the button and the card take touches.
struct RemoteSkywalkOverlay: View {
    let store: StoreOf<RemoteSkywalkFeature>
    let showsGuide: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            if showsGuide {
                RemoteSkywalkGuide(
                    onTurnOn: { store.send(.guideTurnOnTapped) }, onDismiss: { store.send(.guideDismissed) }
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            }
            if store.isButtonShown { RemoteSkywalkButton(store: store) }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, RemoteSkywalkButton.bottomMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        // The button stays where it is when a keyboard appears.
        .ignoresSafeArea(.keyboard)
        .animation(reduceMotion ? nil : .smooth, value: showsGuide)
        .animation(reduceMotion ? nil : .smooth, value: store.isButtonShown)
    }
}
