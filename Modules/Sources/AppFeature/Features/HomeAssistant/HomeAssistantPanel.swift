import HomeAssistant
import SwiftUI

/// The package view with the app's session and its settings window.
struct HomeAssistantPanel: View {
    var compact = false

    var body: some View {
        HomeAssistantPanelView(store: SettingsVM.shared.homeAssistantStore, compact: compact) {
            SettingsVM.shared.selection = .HomeAssistant
            SettingsWindow.shared.show()
        }
    }
}
