import Dependencies
import Extensions
import Foundation
import ScreenGuide

extension ScreenGuidePreferencesClient {
    static let app = Self.userDefaults(.standard)

    static func userDefaults(_ defaults: UserDefaults) -> Self {
        // `UserDefaults` is documented as thread-safe but not declared `Sendable`.
        let defaults = UncheckedSendable(defaults)
        let consent = UserDefaults.Key.screenGuideConsent
        let scope = UserDefaults.Key.screenGuideScope
        return Self(
            scope: { defaults.value.string(forKey: scope).flatMap(ScreenGuideScope.init) ?? .window },
            setScope: { defaults.value.set($0.rawValue, forKey: scope) },
            hasConsent: { defaults.value.stringArray(forKey: consent)?.contains($0) ?? false },
            recordConsent: { id in
                let known = defaults.value.stringArray(forKey: consent) ?? []
                if !known.contains(id) { defaults.value.set(known + [id], forKey: consent) }
            },
            resetConsent: { defaults.value.removeObject(forKey: consent) }
        )
    }
}
