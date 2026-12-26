import Dependencies
import Extensions
import Foundation
import OnlyAgent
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
        let actModel = UserDefaults.Key.screenGuideActModel
        let openListening = UserDefaults.Key.screenGuideOpenListening
        // Version 7 of the text also covers memories.
        // Agreements to earlier versions do not count.
        let versioned = { @Sendable (id: String) in "v7|\(id)" }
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
            allowsOpenListening: { defaults.value.bool(forKey: openListening) },
            setAllowsOpenListening: { defaults.value.set($0, forKey: openListening) },
            allowsAct: { defaults.value.bool(forKey: act) },
            setAllowsAct: { defaults.value.set($0, forKey: act) },
            actsWithoutConfirming: { defaults.value.bool(forKey: unattended) },
            setActsWithoutConfirming: { defaults.value.set($0, forKey: unattended) },
            // What cannot be read, for example from an edited backup, counts as no choice.
            actModel: {
                guard let stored = defaults.value.dictionary(forKey: actModel) as? [String: String],
                      let provider = stored["provider"], ModelProvider(rawValue: provider) != nil,
                      let model = stored["model"], !model.isEmpty else { return nil }
                return ScreenGuideModelChoice(provider: provider, model: model)
            },
            setActModel: { choice in
                guard let choice else { return defaults.value.removeObject(forKey: actModel) }
                defaults.value.set(["provider": choice.provider, "model": choice.model], forKey: actModel)
            }
        )
    }
}
