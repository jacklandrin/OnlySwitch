import ComposableArchitecture
import Extensions
import SwiftUI

/// The bottom panel of edit mode: search, add and reset modules, and finish editing.
public struct OnlyControlGalleryView: View {
    @Bindable var store: StoreOf<OnlyControlLayoutFeature>
    @State private var isConfirmingReset = false

    public init(store: StoreOf<OnlyControlLayoutFeature>) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if store.storage == .unreadable {
                OnlyControlGalleryUnreadableView(store: store)
            } else {
                OnlyControlGalleryContent(store: store)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 230, maxHeight: 230, alignment: .topLeading)
        .onlyControlModuleBackground()
        .confirmationDialog("Reset Layout".localized(), isPresented: $isConfirmingReset) {
            Button("Reset Layout".localized(), role: .destructive) { store.send(.resetTapped) }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Control Gallery".localized()).font(.headline)
            if store.storage != .unreadable {
                TextField("Search Controls".localized(), text: $store.searchQuery.sending(\.searchQueryChanged))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                Button("Reset Layout".localized()) { isConfirmingReset = true }
            }
            Spacer()
            Button("Done".localized()) { store.send(.doneTapped) }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }
}
