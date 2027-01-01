#if os(macOS)
import AppKit
import ComposableArchitecture
import Extensions
import SwiftUI

/// What the connection does, and what the user can do about it.
struct HomeAssistantStatusView: View {
    let store: StoreOf<HomeAssistantFeature>
    /// `nil` on the settings page.
    var openSettings: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headline
            if let detail { HomeAssistantNotice(key: detail) }
            if showsLocalNetworkHint {
                HomeAssistantNotice(
                    key: "For a local address, also check System Settings → Privacy & Security → Local Network.",
                    symbol: "network"
                )
            }
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var headline: some View {
        switch store.phase {
        case .connecting, .authenticating:
            progress("Connecting…")
        case .loading:
            progress("Loading devices…")
        case .connected:
            title("Connected", symbol: "checkmark.circle")
        case .notConfigured:
            title("Connect to your Home Assistant server in Settings.", symbol: "house")
        case .needsToken:
            title("Enter an access token for this address.", symbol: "key")
        case .idle:
            title("Not connected", symbol: "bolt.horizontal.circle")
        case .waiting:
            progress("Trying again…")
        case .authenticationFailed:
            title("Home Assistant did not accept the token.", symbol: "key.slash")
        case .failed:
            title("Not connected", symbol: "exclamationmark.triangle")
        }
    }

    private func title(_ key: String, symbol: String) -> some View {
        Label(key.localized(), systemImage: symbol)
            .font(.callout.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func progress(_ key: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text(key.localized()).font(.callout.weight(.medium))
        }
        .accessibilityElement(children: .combine)
    }

    private var failure: HomeAssistantFailure? {
        switch store.phase {
        case let .waiting(_, failure), let .failed(failure): failure
        default: nil
        }
    }

    private var detail: String? {
        failure.map { HomeAssistantStrings.key(for: $0) }
    }

    private var showsLocalNetworkHint: Bool {
        failure == .unreachable && store.server?.isLocal == true
    }

    @ViewBuilder
    private var actions: some View {
        let phase = store.phase
        let canRetry = phase.needsUser || phase == .idle || phase == .needsToken || failure != nil
        let needsSettings = phase.needsUser || phase == .needsToken || phase == .notConfigured
        HStack(spacing: 10) {
            if canRetry {
                Button("Retry".localized(), systemImage: "arrow.clockwise") { store.send(.retryTapped) }
            }
            if needsSettings, let openSettings {
                Button("Open Settings".localized(), systemImage: "gear", action: openSettings)
            }
            if showsLocalNetworkHint {
                Button("Open System Settings".localized(), action: openLocalNetworkSettings)
            }
        }
        .controlSize(.small)
    }

    private func openLocalNetworkSettings() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }
}
#endif
