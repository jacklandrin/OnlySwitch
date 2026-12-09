import Extensions
import OnlyControl
import SwiftUI

/// System volume or one app's volume. The refresh lease is owned by the reducer, not this view.
struct SoundMixerModuleView: View {
    @ObservedObject private var vm = SoundMixerVM.shared
    let target: OnlyControlMixerTarget
    let entry: OnlyControlCatalogEntry
    let onShowDetails: () -> Void

    var body: some View {
        OnlyControlModuleSurface(title: entry.title) {
            OnlyControlModuleHeader(entry: entry, onShowDetails: onShowDetails)
            Spacer(minLength: 0)
            switch target {
            case .system: systemVolume
            case let .app(bundleID): appVolume(bundleID: bundleID)
            }
            Spacer(minLength: 0)
        }
    }

    private var systemVolume: some View {
        MixerSlider(
            value: vm.systemVolume,
            leadingSymbol: "speaker.fill",
            trailingSymbol: "speaker.wave.3.fill",
            label: "System Volume".localized(),
            onChange: { vm.updateSystemVolume($0, live: true) },
            onCommit: { vm.updateSystemVolume($0, live: false) }
        )
        .disabled(!vm.isSystemVolumeAvailable)
        // `MixerSlider` is gesture-driven, which `.disabled` alone does not stop (as in the panel).
        .allowsHitTesting(vm.isSystemVolumeAvailable)
        .opacity(vm.isSystemVolumeAvailable ? 1 : 0.4)
    }

    @ViewBuilder
    private func appVolume(bundleID: String) -> some View {
        if let row = vm.rows.first(where: { $0.id == bundleID }) {
            HStack(spacing: 6) {
                Button(
                    row.isMuted ? "Unmute".localized() : "Mute".localized(),
                    systemImage: row.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                ) {
                    vm.toggleMute(for: bundleID)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                MixerSlider(
                    value: row.isMuted ? 0 : row.volume,
                    label: entry.title,
                    onChange: { vm.updateVolume($0, for: bundleID, live: true) },
                    onCommit: { vm.updateVolume($0, for: bundleID, live: false) }
                )
            }
        } else {
            Text("Not Running".localized())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
