import SwiftUI

/// Hit testing is confined to this background; child controls never invoke its tap action.
struct RemoteCustomizeBlankSpace: View {
    let isEditing: Bool
    let onExit: () -> Void

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .onTapGesture(perform: onExit)
            .allowsHitTesting(isEditing)
            // Edit/Done and escape are exposed on the page and its cells instead.
            .accessibilityHidden(true)
    }
}
