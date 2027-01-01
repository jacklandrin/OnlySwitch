import Foundation
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeLocalizationTests {
    static let languages = ["cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl",
                            "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant"]

    /// Keys this feature adds to the remote catalog by hand; Xcode must not treat them as extractable.
    static let newKeys = [
        "Customize", "Add Controls", "Add %@", "No Controls Yet",
        "Place switches, buttons and sliders from your other tabs here.",
        "Your saved layout can’t be read. Reset it to start over.",
        "Couldn’t save your layout.", "Disconnected",
        "You can add these now. Using them requires OnlyRemote Plus.",
        "Edit", "Remove", "Move Earlier", "Move Later", "Size", "Small", "Wide", "Full Width",
        "Reset Layout", "Not Running",
        "System Status", "Agent Usage", "%@ %@%% left", "Loading", "Built-ins", "Evolutions", "Shortcuts",
        "Add up to 12 controls for free. Unlock unlimited controls with OnlyRemote Plus.",
        "Unlimited Customize Controls",
        "Place more than 12 switches, buttons, sliders and status modules on each Mac’s Customize page.",
        "Unlimited Customize controls, Sound Mixer, Brightness, Menu Bar Spacing, Home Assistant, Screenshots & Record, Aphrodite personal tools, advanced trackpad gestures and Skywalk Microphone.",
        "Menu Bar Spacing", "%lld points",
        "Customize Your Controls",
        "Touch and hold the screen to edit your controls. Tap an empty area to finish editing.",
        "Play", "Pause", "Next", "Previous", "Not Playing",
        "Work", "Rest", "%@, %@ remaining",
        "Battery", "Charging", "On Battery", "Charged", "Not Charging", "%@ remaining", "%@ until full",
    ]

    /// The string units of one localization by plural form; a string without forms is its own "other".
    static func units(_ localization: Any?) -> [String: [String: Any]] {
        let localization = localization as? [String: Any]
        if let unit = localization?["stringUnit"] as? [String: Any] { return ["other": unit] }
        let plural = (localization?["variations"] as? [String: Any])?["plural"] as? [String: [String: Any]]
        return plural?.compactMapValues { $0["stringUnit"] as? [String: Any] } ?? [:]
    }

    private func catalog() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // OnlyRemoteFeatureTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // Modules
            .deletingLastPathComponent()   // repo root
            .appendingPathComponent("OnlySwitchRemote/Localizable.xcstrings")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return try #require(json?["strings"] as? [String: Any])
    }

    @Test func everyCustomizeKeyIsTranslatedInEveryLanguage() throws {
        let strings = try catalog()
        for key in RemoteCustomizeStrings.keys {
            let entry = try #require(strings[key] as? [String: Any], "missing key \(key)")
            let localizations = try #require(entry["localizations"] as? [String: Any], "no localizations for \(key)")
            for language in Self.languages {
                let units = Self.units(localizations[language])
                #expect(units["other"] != nil, "\(key) [\(language)] missing")
                for unit in units.values {
                    #expect(unit["state"] as? String == "translated", "\(key) [\(language)]")
                    let value = unit["value"] as? String ?? ""
                    #expect(value.isEmpty == false, "\(key) [\(language)] empty")
                    #expect(value.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count,
                            "\(key) [\(language)] format specifiers")
                }
            }
        }
    }

    /// Titles and messages of `RemoteCodexUsageErrorPresentation` and `RemoteClaudeUsageErrorPresentation`.
    /// Placed Agent Usage modules show these titles, so every language (including `en`) must be translated.
    static let agentUsageErrorKeys = [
        "Mac Disconnected", "Update OnlySwitch", "Sign In Required", "Usage Unavailable",
        "Invalid Usage Response", "Couldn’t Load Usage",
        "Connect to the selected Mac to view Codex usage.",
        "Update OnlySwitch on the selected Mac to use Codex Usage.",
        "Sign in to Codex on the selected Mac, then try again.",
        "Codex usage is temporarily unavailable.",
        "The selected Mac returned an invalid usage response.",
        "OnlySwitch couldn’t load Codex usage from the selected Mac.",
        "Connect to the selected Mac to view Claude usage.",
        "Update OnlySwitch on the selected Mac to use Claude Usage.",
        "Sign in to Claude Code on the selected Mac, then try again.",
        "Claude usage is temporarily unavailable.",
        "OnlySwitch couldn’t load Claude usage from the selected Mac.",
    ]

    @Test(arguments: RemoteCustomizeLocalizationTests.agentUsageErrorKeys)
    func agentUsageErrorStringIsTranslatedInEveryLanguage(key: String) throws {
        let strings = try catalog()
        let entry = try #require(strings[key] as? [String: Any], "missing key \(key)")
        let localizations = try #require(entry["localizations"] as? [String: Any], "no localizations for \(key)")
        for language in Self.languages {
            let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            #expect(unit?["state"] as? String == "translated", "\(key) [\(language)]")
            #expect((unit?["value"] as? String ?? "").isEmpty == false, "\(key) [\(language)] empty")
        }
    }

    @Test func newKeysAreUsedByThePageAndAddedManually() throws {
        let strings = try catalog()
        #expect(Set(Self.newKeys).isSubset(of: Set(RemoteCustomizeStrings.keys)))
        #expect(Set(RemoteCustomizeStrings.keys).count == RemoteCustomizeStrings.keys.count, "duplicate keys")
        for key in Self.newKeys {
            let entry = try #require(strings[key] as? [String: Any], "missing key \(key)")
            #expect(entry["extractionState"] as? String == "manual", "\(key) extractionState")
        }
    }
}
