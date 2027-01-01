import ComposableArchitecture
import SwiftUI

/// The Home Assistant tab. Draws `RemoteHomeAssistantPage` and `RemoteHomeAssistantTile`.
struct RemoteHomeAssistantView: View {
    let store: StoreOf<RemoteHomeAssistantFeature>

    var body: some View {
        content
            .navigationTitle("Home Assistant")
    }

    @ViewBuilder
    private var content: some View {
        let page = store.state.page
        switch page {
        case .noMac:
            unavailable("No Mac Selected", symbol: "desktopcomputer", description: "Select a paired Mac from the navigation bar.")
        case .macOffline:
            unavailable("Home Assistant", symbol: "wifi.slash", description: "The selected Mac is offline.")
        case .needsUpgrade:
            unavailable(
                "Home Assistant", symbol: "arrow.up.circle",
                description: "This Mac needs a newer OnlySwitch version to use Home Assistant."
            )
        case .loading:
            ProgressView()
                .accessibilityLabel(Text("Loading"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .notConfigured:
            unavailable(
                "Home Assistant is not set up", symbol: "house",
                description: "Connect to your Home Assistant server in the settings of OnlySwitch on your Mac."
            )
        case .noneSelected:
            unavailable(
                "No devices selected", symbol: "checklist",
                description: "Choose the devices to show here in the Home Assistant settings of OnlySwitch on your Mac."
            )
        case let .unavailable(notice):
            unavailable(
                RemoteHomeAssistantStrings.key(for: notice),
                symbol: notice == .connecting ? "arrow.triangle.2.circlepath" : "exclamationmark.triangle",
                description: RemoteHomeAssistantStrings.detailKey(for: notice)
            )
        case .noMatches, .list:
            // One view for both: otherwise the search field would lose the keyboard when nothing matches.
            RemoteHomeAssistantListView(store: store, page: page)
        }
    }

    private func unavailable(_ title: String, symbol: String, description: String?) -> some View {
        ContentUnavailableView {
            Label(LocalizedStringKey(title), systemImage: symbol)
        } description: {
            if let description { Text(LocalizedStringKey(description)) }
        }
    }
}
