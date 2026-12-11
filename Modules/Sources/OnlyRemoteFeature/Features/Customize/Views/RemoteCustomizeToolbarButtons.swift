import ComposableArchitecture
import SwiftUI

/// Edit/Done and Add for the Customize page, placed in the root toolbar.
struct RemoteCustomizeToolbarButtons: View {
    let store: StoreOf<RemoteCustomizeFeature>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if store.isEditing {
            Button("Add Controls", systemImage: "plus") { store.send(.addButtonTapped) }
                .labelStyle(.iconOnly)
                .disabled(store.canEdit == false)
            Button("Done") { store.send(.doneTapped, animation: animation) }
                .fontWeight(.semibold)
        } else {
            Button("Edit") { store.send(.editTapped, animation: animation) }
                .disabled(store.canEdit == false)
        }
    }

    private var animation: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .snappy }
}
