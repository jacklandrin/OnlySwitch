import ComposableArchitecture
import Extensions
import SwiftUI

/// Automation-access affordances. Large cards show the explanation; compact ones show a button with help text.
struct NowPlayingAccessRow: View {
    let store: StoreOf<NowPlayingFeature>
    let snapshot: NowPlayingSnapshot
    let appName: String
    let showsExplanation: Bool

    var body: some View {
        switch snapshot.access {
        case .notDetermined:
            VStack(alignment: .leading, spacing: 4) {
                if showsExplanation { explanation("Allow OnlySwitch to control %@ to show artwork, progress and previous track.") }
                HStack(spacing: 6) {
                    Button("Grant Access".localized()) { store.send(.grantAccessTapped(snapshot.source)) }
                        .controlSize(.small)
                        .disabled(store.requestingAccess.contains(snapshot.source))
                    if store.requestingAccess.contains(snapshot.source) { ProgressView().controlSize(.small) }
                }
            }
        case .denied:
            VStack(alignment: .leading, spacing: 4) {
                if showsExplanation { explanation("OnlySwitch is not allowed to control %@. Turn it on in System Settings → Privacy & Security → Automation.") }
                Button("Open System Settings".localized()) { store.send(.openAutomationSettingsTapped) }
                    .controlSize(.small)
            }
        case .appNotRunning:
            Button("Open %@".localizeWithFormat(arguments: appName)) { store.send(.openAppTapped(snapshot.source)) }
                .controlSize(.small)
        case .notRequired, .granted, .unavailable:
            EmptyView()
        }
    }

    private func explanation(_ key: String) -> some View {
        Text(key.localizeWithFormat(arguments: appName))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}
