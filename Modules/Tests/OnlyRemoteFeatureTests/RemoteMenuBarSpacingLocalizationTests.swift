import Foundation
import Testing
@testable import OnlyRemoteFeature

struct RemoteMenuBarSpacingLocalizationTests {
    /// What the page, its sheet, the module and the paywall say.
    private static let keys = [
        "Menu Bar Spacing", "Spacing", "%lld points", "Reset to Default", "Apply Now",
        "Set the space between your Mac’s menu bar icons.",
        "Applies to apps opened from now on. Running apps keep their old spacing until they are reopened.",
        "%lld apps still use the old spacing (estimated).",
        "All listed apps use this spacing (estimated).",
        "Quit and reopen these apps?",
        "OnlySwitch asks each app to quit and opens it again. Apps with unsaved changes may ask you first.",
        "Has a Dock icon. Save your work first.",
        "Already uses this spacing", "Quit and Reopen",
        "Reopening apps: %lld of %lld",
        "Restart these yourself",
        "System icons change after you log out and log in again.",
        "Some apps did not answer. The list may be incomplete.",
        "No apps with menu bar icons found.",
        "On your Mac, allow OnlySwitch to control apps in System Settings > Privacy & Security.",
        "Relaunch OnlySwitch on your Mac to update its own icons.",
        "This Mac needs a newer OnlySwitch version to use Menu Bar Spacing.",
        "These apps were not reopened", "Reopening apps…", "Could not save the spacing. Try again.",
        "Menu Bar Spacing requires an active OnlyRemote Plus subscription.",
        "Looking for apps…", "Your Mac did not answer in time.", "Try Again",
        "Quitting this app can interrupt you. Select it only if you are sure.",
        "Unlimited Customize controls, Sound Mixer, Brightness, Menu Bar Spacing, Home Assistant, Screenshots & Record, Aphrodite personal tools, advanced trackpad gestures and Skywalk Microphone.",
    ]

    /// Names stay as they are in every language.
    private static let names = ["OnlySwitch", "OnlyRemote Plus"]

    @Test(arguments: keys)
    func stringIsTranslatedInEveryLanguage(key: String) throws {
        let entry = try #require(try catalog()[key] as? [String: Any], "missing key \(key)")
        #expect(entry["extractionState"] as? String == "manual", "\(key) extractionState")
        let localizations = try #require(entry["localizations"] as? [String: Any], "no localizations for \(key)")

        for language in RemoteCustomizeLocalizationTests.languages {
            let forms = RemoteCustomizeLocalizationTests.units(localizations[language])
            #expect(forms["other"] != nil, "\(key) [\(language)] missing")
            for (form, unit) in forms {
                let value = unit["value"] as? String ?? ""
                #expect(unit["state"] as? String == "translated", "\(key) [\(language)]")
                #expect(value.isEmpty == false, "\(key) [\(language)] empty")
                #expect(specifierCount(value) == specifierCount(key), "\(key) [\(language)] format specifiers")
                if language == "en", form == "other" { #expect(value == key) }
                for name in Self.names where key.contains(name) {
                    #expect(value.contains(name), "\(key) [\(language)] \(name)")
                }
            }
        }
    }

    @Test(arguments: ["%lld points", "%lld apps still use the old spacing (estimated)."])
    func englishHasASingular(key: String) throws {
        let entry = try #require(try catalog()[key] as? [String: Any])
        let localizations = try #require(entry["localizations"] as? [String: Any])
        let one = RemoteCustomizeLocalizationTests.units(localizations["en"])["one"]?["value"] as? String
        #expect(one != nil && one != key)
    }

    /// Counts both plain (`%lld`) and positional (`%1$lld`) specifiers.
    private func specifierCount(_ text: String) -> Int {
        text.matches(of: #/%(?:\d+\$)?lld/#).count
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
}
