import AppKit
import MenuBarSpacing
import SwiftUI

/// The package view with the two things only the app knows: app icons and the permission pane's name.
struct MenuBarSpacingPanel: View {
    var compact = false
    var managesScrolling = true

    var body: some View {
        MenuBarSpacingView(
            store: SettingsVM.shared.menuBarSpacingStore,
            compact: compact,
            managesScrolling: managesScrolling,
            permissionHintKey: AccessibilityPermissionPane.current.retryKey,
            appIcon: { bundleID in
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                    .map { Image(nsImage: NSWorkspace.shared.icon(forFile: $0.path)) }
            }
        )
    }
}
