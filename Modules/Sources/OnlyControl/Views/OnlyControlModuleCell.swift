import ComposableArchitecture
import Extensions
import SwiftUI

/// One grid cell: the module content plus edit chrome and the "Edit Controls" context menu.
struct OnlyControlModuleCell<Content: View>: View {
    let store: StoreOf<OnlyControlLayoutFeature>
    let module: OnlyControlResolvedModule
    let content: (OnlyControlResolvedModule) -> Content

    var body: some View {
        content(module)
            // Arranging chrome only when the layout can change; an unreadable layout offers just "Reset Layout".
            .modifier(OnlyControlModuleEditChrome(module: module, isEditing: store.isEditing && store.canEdit) {
                store.send($0)
            })
            .contextMenu {
                if store.canEnterEditMode, !store.isEditing {
                    Button("Edit Controls".localized(), systemImage: "slider.horizontal.3") { store.send(.editTapped) }
                }
            }
            .layoutValue(key: OnlyControlGridSpanKey.self, value: module.size.span)
    }
}
