import Foundation
import OSLog
import Extensions

/// Access to the system's "Show menu bar background" setting.
struct MenuBarBackgroundClient {
    /// `nil` when the setting is unavailable on this macOS version.
    var isShown: @MainActor () -> Bool?
    var setShown: @MainActor (Bool) -> Void
}

extension MenuBarBackgroundClient {
    private typealias Getter = @convention(c) () -> Bool
    private typealias Setter = @convention(c) (_ shown: Bool, _ notify: Bool) -> Void

    /// Uses private SkyLight symbols, looked up at runtime so older systems do nothing.
    @MainActor static let live: MenuBarBackgroundClient = {
        let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        let getter = handle
            .flatMap { dlsym($0, "SLSGetMenuBarUseBlurredAppearance") }
            .map { unsafeBitCast($0, to: Getter.self) }
        let setter = handle
            .flatMap { dlsym($0, "SLSSetMenuBarUseBlurredAppearance") }
            .map { unsafeBitCast($0, to: Setter.self) }
        guard let getter, let setter else {
            Logger.internalSwitch.warning("menu bar background setting is unavailable on this macOS version")
            return MenuBarBackgroundClient(isShown: { nil }, setShown: { _ in })
        }
        return MenuBarBackgroundClient(
            isShown: { getter() },
            setShown: { shown in
                Logger.internalSwitch.info("setting menu bar background shown: \(shown, privacy: .public)")
                setter(shown, true)
            }
        )
    }()
}

/// Turns the menu bar background off while the Hide Notch strip is shown, since macOS
/// paints it over the strip, and turns it back on only if it was turned off here.
@MainActor
final class MenuBarBackgroundSuppressor {
    private let client: MenuBarBackgroundClient
    private let defaults: UserDefaults
    private let key = UserDefaults.Key.hideTopNotchRestoresMenuBarBackground

    init(client: MenuBarBackgroundClient, defaults: UserDefaults) {
        self.client = client
        self.defaults = defaults
    }

    func setSuppressed(_ suppressed: Bool) {
        if suppressed {
            guard client.isShown() == true else { return }
            // Recorded first, so a crash after hiding can still be undone on relaunch.
            defaults.set(true, forKey: key)
            client.setShown(false)
        } else if defaults.bool(forKey: key) {
            client.setShown(true)
            defaults.removeObject(forKey: key)
        }
    }
}
