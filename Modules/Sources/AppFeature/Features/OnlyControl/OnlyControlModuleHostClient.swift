import AppKit
import ComposableArchitecture
import DisplayBrightness
import Extensions
import Foundation
import HomeAssistant
import OnlyControl

/// Starts and stops the shared services that Only Control modules read from.
struct OnlyControlModuleHostClient: Sendable {
    var setSoundMixerActive: @MainActor @Sendable (Bool) -> Void = { _ in }
    var setBrightnessActive: @MainActor @Sendable (Bool) -> Void = { _ in }
    var setMenuBarSpacingActive: @MainActor @Sendable (Bool) -> Void = { _ in }
    /// Registers or removes a host of the Home Assistant session, also without a server: it connects once there is one.
    var setHomeAssistantActive: @MainActor @Sendable (Bool) -> Void = { _ in }
    /// One element whenever the Home Assistant part of `catalogInput` may have changed since the call.
    var homeAssistantCatalogChanges: @MainActor @Sendable () -> AsyncStream<Void> = { AsyncStream { $0.finish() } }
    /// `storedMixerBundleIDs`: `mixer.app.*` ids already in the layout, kept available while the app is not running.
    /// `storedEntityIDs`: the entity ids of `ha.*` in the layout, kept available when they are unticked or missing.
    var catalogInput: @MainActor @Sendable (
        _ controls: [ControlItemViewState], _ storedMixerBundleIDs: [String], _ storedEntityIDs: [String]
    ) -> OnlyControlCatalogInput = { controls, _, _ in
            .init(controls: controls, mixer: nil, isBrightnessAvailable: false)
        }
}

extension OnlyControlModuleHostClient: DependencyKey {
    static let testValue = Self()

    static var liveValue: Self {
        let leaseID = UUID()
        let brightnessHostID = UUID()
        let menuBarSpacingHostID = UUID()
        let homeAssistantHostID = UUID()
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
            setHomeAssistantActive: { active in
                SettingsVM.shared.homeAssistantStore.send(
                    active ? .appeared(hostID: homeAssistantHostID) : .disappeared(hostID: homeAssistantHostID)
                )
            },
            homeAssistantCatalogChanges: {
                HomeAssistantFeature.catalogChanges(of: SettingsVM.shared.homeAssistantStore)
            },
            catalogInput: { controls, storedMixerBundleIDs, storedEntityIDs in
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
                    hasInternalBattery: MacBatteryReader.live.hasInternalBattery(),
                    homeAssistant: SettingsVM.shared.homeAssistantStore.state.onlyControlItems(placedIDs: storedEntityIDs)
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
