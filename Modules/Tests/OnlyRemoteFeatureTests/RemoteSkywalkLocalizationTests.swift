import Foundation
import Testing
@testable import OnlyRemoteFeature

struct RemoteSkywalkLocalizationTests {
    /// What the button, its notices, the guide, the setting and the paywall say.
    private static let requiredKeys = [
        "Skywalk Microphone", "Show Skywalk Button",
        "Hold the button at the bottom of the screen and speak to Skywalk on your Mac. Audio goes only to your paired Mac and is never stored. Requires macOS 26 or later on the Mac.",
        "Talk to Skywalk", "Double-tap to start speaking, and again to send.",
        "Talk to Skywalk from This Device",
        "Hold a button and speak. Your Mac listens through this device, and Skywalk answers on the Mac.",
        "Turn On", "Not Now",
        "Listening…", "Slide away to cancel", "Release to Cancel", "Transcribing on your Mac…",
        "Microphone Access Is Off", "Allow microphone access for OnlyRemote in Settings to talk to Skywalk.",
        "Skywalk Microphone requires an active OnlyRemote Plus subscription.",
        "Hold a button on your iPhone or iPad and speak to Skywalk on your Mac.",
        "Unlimited Customize controls, Sound Mixer, Brightness, Menu Bar Spacing, Home Assistant, Screenshots & Record, Aphrodite personal tools, advanced trackpad gestures and Skywalk Microphone.",
    ]

    /// Names stay as they are in every language.
    private static let names = ["Skywalk", "OnlyRemote Plus", "OnlyRemote", "OnlySwitch", "macOS 26"]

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

    @Test func theListIsComplete() {
        let keys = Set(RemoteSkywalkStrings.keys)
        #expect(keys.count == RemoteSkywalkStrings.keys.count, "duplicate keys")
        for key in Self.requiredKeys { #expect(keys.contains(key), "\(key)") }
        for notice in RemoteSkywalkNotice.allCases { #expect(keys.contains(notice.message.key), "\(notice)") }
        #expect(Set(RemoteSkywalkNotice.allCases.map(\.message.key)).count == RemoteSkywalkNotice.allCases.count)
    }

    @Test func everyKeyIsTranslatedInEveryLanguage() throws {
        let strings = try catalog()
        for key in RemoteSkywalkStrings.keys {
            let entry = try #require(strings[key] as? [String: Any], "missing key \(key)")
            let localizations = try #require(entry["localizations"] as? [String: Any], "no localizations for \(key)")
            for language in RemoteCustomizeLocalizationTests.languages {
                let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
                #expect(unit?["state"] as? String == "translated", "\(key) [\(language)]")
                let value = unit?["value"] as? String ?? ""
                #expect(value.isEmpty == false, "\(key) [\(language)] empty")
                if language == "en" { #expect(value == key) }
                for name in Self.names where key.contains(name) {
                    #expect(value.contains(name), "\(key) [\(language)] \(name)")
                }
            }
        }
    }

    /// Xcode must not drop keys that it cannot find in the code of the app target.
    @Test func keysAreAddedManually() throws {
        let strings = try catalog()
        for key in RemoteSkywalkStrings.keys {
            let entry = try #require(strings[key] as? [String: Any], "missing key \(key)")
            #expect(entry["extractionState"] as? String == "manual", "\(key) extractionState")
        }
    }

    @Test(arguments: [
        "Unlimited Customize controls, Sound Mixer, Brightness, Screenshots & Record, Aphrodite personal tools and advanced trackpad gestures.",
        "Unlimited Customize controls, Sound Mixer, Brightness, Screenshots & Record, Aphrodite personal tools, advanced trackpad gestures and Skywalk Microphone.",
        "Unlimited Customize controls, Sound Mixer, Brightness, Menu Bar Spacing, Screenshots & Record, Aphrodite personal tools, advanced trackpad gestures and Skywalk Microphone.",
    ])
    func oldMembershipDescriptionsAreGone(old: String) throws {
        #expect(try catalog()[old] == nil)
        #expect(RemoteCustomizeStrings.keys.contains(old) == false)
        #expect(RemoteSkywalkStrings.keys.contains(old) == false)
    }
}
