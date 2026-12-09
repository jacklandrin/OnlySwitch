import Extensions
import SwiftUI

/// Lists the sizes a module allows and marks the current one.
struct OnlyControlSizeMenu: View {
    let module: OnlyControlResolvedModule
    let send: (OnlyControlLayoutFeature.Action) -> Void

    var body: some View {
        Menu {
            ForEach(module.kind.allowedSizes, id: \.self) { size in
                Button {
                    send(.resizeTapped(id: module.id, size: size))
                } label: {
                    if size == module.size {
                        Label(size.titleKey.localized(), systemImage: "checkmark")
                    } else {
                        Text(size.titleKey.localized())
                    }
                }
            }
        } label: {
            Label("Size".localized(), systemImage: "arrow.up.left.and.arrow.down.right")
                .labelStyle(.iconOnly)
                .font(.caption.bold())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(6)
        .background(.thinMaterial, in: Circle())
        .help("Size".localized())
    }
}
