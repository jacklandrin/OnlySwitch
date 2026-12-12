import Reorderable
import SwiftUI

/// The module grid. Long-press drag reorders in edit mode; spans come from each module's size.
struct RemoteCustomizeModuleGrid<Content: View>: View {
    let modules: [RemoteCustomizeModule]
    let isEditing: Bool
    /// Owned by the page so a drop released outside the grid can still clear it.
    @Binding var active: RemoteCustomizeModule?
    let onBlankTap: () -> Void
    let minimumCellSide: CGFloat
    let send: (RemoteCustomizeFeature.Action) -> Void
    @ViewBuilder let content: (RemoteCustomizeModule) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RemoteCustomizeGridLayout(minimumCellSide: minimumCellSide) {
            if isEditing {
                ReorderableForeach(modules, active: $active) { module in
                    cell(module)
                } preview: { module in
                    content(module)
                } moveAction: { source, destination in
                    send(.moveModules(fromOffsets: source, toOffset: destination))
                } onEnded: {
                    send(.moveEnded)
                }
            } else {
                ForEach(modules) { cell($0) }
            }
        }
        .reorderableForEachContainer(active: $active) { send(.moveEnded) }
        // The drop catcher makes gaps hit-testable, so they would swallow taps meant for the blank space.
        // Cells absorb their own taps in edit mode. Outside edit mode the gesture is off entirely.
        .gesture(TapGesture().onEnded { onBlankTap() }, including: isEditing ? .all : .subviews)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy, value: modules)
    }

    private func cell(_ module: RemoteCustomizeModule) -> some View {
        RemoteCustomizeGlassBoundary { content(module) }
            .modifier(RemoteCustomizeEditChrome(module: module, isEditing: isEditing, send: send))
            .layoutValue(key: RemoteCustomizeGridSpanKey.self, value: module.size.span)
    }
}
