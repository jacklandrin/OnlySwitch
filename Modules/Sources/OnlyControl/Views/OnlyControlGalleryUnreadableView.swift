import ComposableArchitecture
import Extensions
import SwiftUI

/// Shown instead of the gallery when the saved layout cannot be read. Reset is the only way forward.
struct OnlyControlGalleryUnreadableView: View {
    let store: StoreOf<OnlyControlLayoutFeature>

    var body: some View {
        ContentUnavailableView {
            Label("Reset Layout".localized(), systemImage: "exclamationmark.triangle")
        } description: {
            Text("Your saved Controls layout could not be read. Reset it to edit.".localized())
        } actions: {
            Button("Reset Layout".localized()) { store.send(.resetTapped) }
        }
    }
}
