#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// Address, token, status, removal and the choice of the devices in the tab.
public struct HomeAssistantSettingsView: View {
    let store: StoreOf<HomeAssistantFeature>

    @State private var collapsed: Set<HomeAssistantSection.Kind> = []

    public init(store: StoreOf<HomeAssistantFeature>) {
        self.store = store
    }

    private var settings: StoreOf<HomeAssistantSettingsFeature> {
        store.scope(state: \.settings, action: \.settings)
    }

    public var body: some View {
        ScrollView {
            // One lazy stack for the whole page: the device rows are its own children.
            LazyVStack(alignment: .leading, spacing: 0) {
                connectionCard
                if store.server != nil {
                    statusCard
                        .padding(.top, 18)
                    HomeAssistantDeviceSelectionView(store: store, collapsed: $collapsed)
                }
            }
            .padding(24)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .homeAssistantHost(store)
        .onAppear { settings.send(.appeared) }
        .alert(
            alertTitle,
            isPresented: Binding(get: { store.settings.confirmation != nil }, set: { _ in }),
            presenting: store.settings.confirmation
        ) { confirmation in
            Button(confirmTitle(confirmation), role: .destructive) { settings.send(.confirmationAccepted) }
            Button("Cancel".localized(), role: .cancel) { settings.send(.confirmationDismissed) }
        } message: { confirmation in
            Text(message(confirmation))
        }
    }

    private var connectionCard: some View {
        let page = store.settings
        return VStack(alignment: .leading, spacing: 10) {
            Text("Home Assistant Address".localized()).font(.headline)
            TextField(
                "Home Assistant Address".localized(),
                text: Binding(get: { store.settings.address }, set: { settings.send(.addressChanged($0)) }),
                prompt: Text(verbatim: "http://homeassistant.local:8123")
            )
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .accessibilityLabel("Home Assistant Address".localized())

            Text("Access Token".localized()).font(.headline)
            SecureField(
                "Access Token".localized(),
                text: Binding(get: { store.settings.token }, set: { settings.send(.tokenChanged($0)) })
            )
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Access Token".localized())
            .onSubmit { settings.send(.connectTapped) }
            if page.isTokenSaved {
                HomeAssistantNotice(key: "Saved in Keychain", symbol: "lock")
                caption("Enter a new token to replace it.")
            }
            caption("In Home Assistant, open your profile, then Security, and create a long-lived access token. It is shown only once.")
            caption("Use a Home Assistant user without administrator rights if possible.")

            HStack(spacing: 8) {
                Button("Connect".localized()) { settings.send(.connectTapped) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!page.canConnect)
                if page.isVerifying {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    caption("Connecting…")
                }
            }
            if let failure = page.failure {
                HomeAssistantNotice(key: key(for: failure))
            }
        }
        .disabled(page.isVerifying || page.isRemoving)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(HomeAssistantSurface())
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Status".localized()).font(.headline)
            if let origin = store.server?.origin {
                Text(verbatim: origin)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HomeAssistantStatusView(store: store)
            Button("Remove Server".localized(), role: .destructive) { settings.send(.removeTapped) }
                .disabled(store.settings.isVerifying || store.settings.isRemoving)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(HomeAssistantSurface())
    }

    private func caption(_ key: String) -> some View {
        Text(key.localized())
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func key(for failure: HomeAssistantSettingsFeature.Failure) -> String {
        switch failure {
        case let .address(error): HomeAssistantStrings.key(for: error)
        case .verification(.tokenRejected): "Home Assistant did not accept the token."
        case let .verification(.failed(reason)): HomeAssistantStrings.key(for: reason)
        case .tokenNotSaved: "The access token could not be saved in the Keychain. Nothing was changed."
        case .tokenNotRemoved: "The access token could not be removed from the Keychain. The server was kept."
        }
    }

    private var alertTitle: String {
        switch store.settings.confirmation {
        case .removal: "Remove the Home Assistant server?".localized()
        default: "Connect without encryption?".localized()
        }
    }

    private func confirmTitle(_ confirmation: HomeAssistantSettingsFeature.Confirmation) -> String {
        switch confirmation {
        case .unencrypted: "Connect Anyway".localized()
        case .removal: "Remove Server".localized()
        }
    }

    private func message(_ confirmation: HomeAssistantSettingsFeature.Confirmation) -> String {
        switch confirmation {
        case let .unencrypted(server):
            String(
                format: "The connection to %@ is not encrypted. Others on the way can read the access token and control your home."
                    .localized(),
                server.origin
            )
        case .removal:
            "The access token is deleted from the Keychain. Nothing changes in Home Assistant.".localized()
        }
    }
}
#endif
