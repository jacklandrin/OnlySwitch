import ComposableArchitecture
import Reorderable
import SwiftUI

/// The Controls page grid. Reorderable in edit mode; spans come from the layout's resolved modules.
public struct OnlyControlModuleGrid<Content: View>: View {
    let store: StoreOf<OnlyControlLayoutFeature>
    let columns: Int
    let content: (OnlyControlResolvedModule) -> Content
    @State private var active: OnlyControlResolvedModule?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        store: StoreOf<OnlyControlLayoutFeature>,
        columns: Int = OnlyControlGridPacker.defaultColumns,
        @ViewBuilder content: @escaping (OnlyControlResolvedModule) -> Content
    ) {
        self.store = store
        self.columns = columns
        self.content = content
    }

    public var body: some View {
        let modules = store.modules
        OnlyControlGridLayout(columns: columns) {
            if store.isEditing && store.canEdit {
                ReorderableForeach(modules, active: $active) { module in
                    OnlyControlModuleCell(store: store, module: module, content: content)
                } preview: { module in
                    content(module)
                        .frame(width: Self.previewLength(module.size.span.columns),
                               height: Self.previewLength(module.size.span.rows))
                } moveAction: { from, to in
                    store.send(.moveModules(fromOffsets: from, toOffset: to))
                } onEnded: {
                    store.send(.moveEnded)
                }
            } else {
                ForEach(modules) { module in
                    OnlyControlModuleCell(store: store, module: module, content: content)
                }
            }
        }
        .reorderableForEachContainer(active: $active) { store.send(.moveEnded) }
        .animation(.snappy, value: modules.map(\.id))
        .animation(resizeAnimation, value: modules.map(\.size))
    }

    /// Resizing moves neighbours too, so it uses a slower, softer spring than reordering.
    /// Reduce Motion swaps the movement for a short cross-fade.
    private var resizeAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.18)
    }

    /// Approximate drag-preview side for `cells` grid cells (≈83 pt cells, 12 pt spacing).
    private static func previewLength(_ cells: Int) -> CGFloat {
        CGFloat(cells) * 83 + CGFloat(max(cells - 1, 0)) * 12
    }
}
