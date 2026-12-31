import AppKit
import ComposableArchitecture
import DisplayBrightness
import Extensions
import Foundation
import OnlyControl

/// Starts and stops the shared services that Only Control modules read from.
struct OnlyControlModuleHostClient: Sendable {
    var setSoundMixerActive: @MainActor @Sendable (Bool) -> Void = { _ in }
    var setBrightnessActive: @MainActor @Sendable (Bool) -> Void = { _ in }
    var setMenuBarSpacingActive: @MainActor @Sendable (Bool) -> Void = { _ in }
    /// `storedMixerBundleIDs`: `mixer.app.*` ids already in the layout, kept available while the app is not running.
    var catalogInput: @MainActor @Sendable (_ controls: [ControlItemViewState], _ storedMixerBundleIDs: [String])
        -> OnlyControlCatalogInput = { controls, _ in
            .init(controls: controls, mixer: nil, isBrightnessAvailable: false)
        }
}

extension OnlyControlModuleHostClient: DependencyKey {
    static let testValue = Self()

    static var liveValue: Self {
        let leaseID = UUID()
        let brightnessHostID = UUID()
        let menuBarSpacingHostID = UUID()
        return Self(
            setSoundMixerActive: { SoundMixerVM.shared.setAutoRefreshLease(leaseID, active: $0) },
            setBrightnessActive: { active in
                SettingsVM.shared.brightnessStore.send(
                    active ? .appeared(hostID: brightnessHostID) : .disappeared(hostID: brightnessHostID)
                )
            },
            setMenuBarSpacingActive: { active in
                SettingsVM.shared.menuBarSpacingStore.send(
                    active ? .appeared(hostID: menuBarSpacingHostID) : .disappeared(hostID: menuBarSpacingHostID)
                )
            },
            catalogInput: { controls, storedMixerBundleIDs in
                let mixer = SoundMixerVM.shared
                var apps = mixer.rows.map {
                    OnlyControlCatalogInput.MixerApp(
                        bundleID: $0.id,
                        name: $0.name,
                        iconData: $0.icon?.resizeMaintainingAspectRatio(withSize: NSSize(width: 32, height: 32))?.pngData
                    )
                }
                // Stored but not currently playing: keep them while the app is installed.
                for bundleID in storedMixerBundleIDs where !apps.contains(where: { $0.bundleID == bundleID }) {
                    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { continue }
                    apps.append(.init(bundleID: bundleID, name: FileManager.default.displayName(atPath: url.path), iconData: nil))
                }
                return .init(
                    controls: controls,
                    mixer: mixer.enabled ? .init(apps: apps) : nil,
                    isBrightnessAvailable: UserDefaults.isDisplayBrightnessEnabled(),
                    hasInternalBattery: MacBatteryReader.live.hasInternalBattery()
                )
            }
        )
    }
}

extension DependencyValues {
    var onlyControlModuleHost: OnlyControlModuleHostClient {
        get { self[OnlyControlModuleHostClient.self] }
        set { self[OnlyControlModuleHostClient.self] = newValue }
    }
}
