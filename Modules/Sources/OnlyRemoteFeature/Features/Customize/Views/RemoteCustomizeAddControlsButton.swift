import ComposableArchitecture
import SwiftUI

/// Fixed editing action, kept above the home indicator while the grid scrolls.
struct RemoteCustomizeAddControlsButton: View {
    @Environment(\.remotePageBottomInset) private var bottomInset
    let store: StoreOf<RemoteCustomizeFeature>
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if #available(iOS 26, *), reduceTransparency == false {
                Button("Add Controls", systemImage: "plus") { store.send(.addButtonTapped) }
                    .buttonStyle(.glass)
            } else {
                Button("Add Controls", systemImage: "plus") { store.send(.addButtonTapped) }
                    .buttonStyle(.bordered)
                    .background(reduceTransparency ? AnyShapeStyle(.background) : AnyShapeStyle(.thinMaterial), in: Capsule())
            }
        }
        .controlSize(.large)
        .frame(minHeight: 44)
        .padding(.horizontal, 24)
        .padding(.bottom, bottomInset)
        .padding(.top, 8)
    }
}
