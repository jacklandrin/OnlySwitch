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
        let speaks = UserDefaults.Key.screenGuideSpeaksReplies
        let switches = UserDefaults.Key.screenGuideSwitchControl
        let apps = UserDefaults.Key.screenGuideAppControl
        let locale = UserDefaults.Key.screenGuideSpeechLocale
        let act = UserDefaults.Key.screenGuideAct
        let unattended = UserDefaults.Key.screenGuideActWithoutConfirming
        // Version 4 of the text also names the conversation and the pictures of a lesson. Agreements to earlier versions
        // do not count.
        let versioned = { @Sendable (id: String) in "v4|\(id)" }
        return Self(
            scope: { defaults.value.string(forKey: scope).flatMap(ScreenGuideScope.init) ?? .window },
            setScope: { defaults.value.set($0.rawValue, forKey: scope) },
            hasConsent: { defaults.value.stringArray(forKey: consent)?.contains(versioned($0)) ?? false },
            recordConsent: { destination in
                let id = versioned(destination)
                let known = defaults.value.stringArray(forKey: consent) ?? []
                if !known.contains(id) { defaults.value.set(known + [id], forKey: consent) }
            },
            resetConsent: { defaults.value.removeObject(forKey: consent) },
            speaksReplies: { defaults.value.bool(forKey: speaks) },
            setSpeaksReplies: { defaults.value.set($0, forKey: speaks) },
            allowsSwitchControl: { defaults.value.object(forKey: switches) as? Bool ?? true },
            setAllowsSwitchControl: { defaults.value.set($0, forKey: switches) },
            allowsAppControl: { defaults.value.object(forKey: apps) as? Bool ?? true },
            setAllowsAppControl: { defaults.value.set($0, forKey: apps) },
            speechLocale: { defaults.value.string(forKey: locale) },
            setSpeechLocale: { defaults.value.set($0, forKey: locale) },
            allowsAct: { defaults.value.bool(forKey: act) },
            setAllowsAct: { defaults.value.set($0, forKey: act) },
            actsWithoutConfirming: { defaults.value.bool(forKey: unattended) },
            setActsWithoutConfirming: { defaults.value.set($0, forKey: unattended) }
        )
    }
}
