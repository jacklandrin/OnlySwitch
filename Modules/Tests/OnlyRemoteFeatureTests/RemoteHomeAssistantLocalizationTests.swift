import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteHomeAssistantLocalizationTests {
    /// Names stay as they are in every language.
    private static let names = ["Home Assistant", "OnlySwitch", "OnlyRemote Plus"]
    /// Keys that are not the English text.
    private static let stateKeys = RemoteHomeAssistantStrings.keys.filter { $0.hasPrefix("Home Assistant State ") }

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

    @Test(arguments: RemoteHomeAssistantStrings.keys)
    func everyKeyIsTranslatedInEveryLanguage(key: String) throws {
        let entry = try #require(try catalog()[key] as? [String: Any], "missing key \(key)")
        let localizations = try #require(entry["localizations"] as? [String: Any], "no localizations for \(key)")
        for language in RemoteCustomizeLocalizationTests.languages {
            let unit = RemoteCustomizeLocalizationTests.units(localizations[language])["other"]
            let value = unit?["value"] as? String ?? ""
            #expect(unit?["state"] as? String == "translated", "\(key) [\(language)]")
            #expect(value.isEmpty == false, "\(key) [\(language)] empty")
            guard Self.stateKeys.contains(key) == false else {
                #expect(value.contains("Home Assistant") == false, "\(key) [\(language)] shows the key")
                continue
            }
            if language == "en" { #expect(value == key) }
            for name in Self.names where key.contains(name) {
                #expect(value.contains(name), "\(key) [\(language)] \(name)")
            }
        }
    }

    /// Xcode must not drop keys that it cannot find in the code of the app target.
    @Test func newKeysAreAddedManually() throws {
        let strings = try catalog()
        for key in RemoteHomeAssistantStrings.keys where RemoteHomeAssistantStrings.reused.contains(key) == false {
            let entry = strings[key] as? [String: Any]
            #expect(entry?["extractionState"] as? String == "manual", "\(key) extractionState")
        }
    }

    @Test func theListHasEveryTextTheCodeCanShow() {
        let keys = Set(RemoteHomeAssistantStrings.keys)
        #expect(keys.count == RemoteHomeAssistantStrings.keys.count, "duplicate keys")
        let failures: [RemoteHomeAssistantCommandResult.Failure] = [
            .notFound, .notSupported, .unavailable, .notConnected, .rejected, .unconfirmed,
        ]
        for failure in failures { #expect(keys.contains(RemoteHomeAssistantStrings.key(for: failure)), "\(failure)") }
        for status in RemoteHomeAssistantTile.Status.allCases {
            let key = RemoteHomeAssistantStrings.key(for: status)
            #expect((key == nil) == (status == .ready || status == .loading), "\(status)")
            if let key { #expect(keys.contains(key), "\(status)") }
        }
        for notice in RemoteHomeAssistantPage.Notice.allCases {
            #expect(keys.contains(RemoteHomeAssistantStrings.key(for: notice)), "\(notice)")
            let detail = RemoteHomeAssistantStrings.detailKey(for: notice)
            #expect((detail == nil) == (notice == .connecting), "\(notice)")
            if let detail { #expect(keys.contains(detail), "\(notice)") }
        }
        for state in ["on", "off", "unknown", "unavailable", "open", "closed", "locked", "unlocked", "home", "not_home"] {
            #expect(RemoteHomeAssistantStrings.key(forState: state).map(keys.contains) == true, "\(state)")
        }
        #expect(RemoteHomeAssistantStrings.key(forState: "heat_cool") == nil)
    }

    @Test func everyReasonHasItsOwnText() {
        typealias Strings = RemoteHomeAssistantStrings
        #expect(Strings.key(for: .notFound) == "Not found in Home Assistant")
        #expect(Strings.key(for: .notSupported) == "This is not possible with this device.")
        #expect(Strings.key(for: RemoteHomeAssistantCommandResult.Failure.unavailable) == "Unavailable")
        #expect(Strings.key(for: .notConnected) == "Home Assistant is offline")
        #expect(Strings.key(for: .rejected) == "Home Assistant refused the command.")
        #expect(Strings.key(for: .unconfirmed) == "Not confirmed. Check the device.")
        let statusKeys = RemoteHomeAssistantTile.Status.allCases.compactMap { Strings.key(for: $0) }
        #expect(Set(statusKeys).count == statusKeys.count)
        #expect(statusKeys.count == RemoteHomeAssistantTile.Status.allCases.count - 2)
    }

    @Test(arguments: [RemotePlusFeature.homeAssistant])
    func thePaywallTextsAreInTheList(feature: RemotePlusFeature) {
        for key in [
            "Home Assistant", "Home Assistant requires an active OnlyRemote Plus subscription.",
            "Control the Home Assistant devices you chose in OnlySwitch on your Mac.",
        ] { #expect(RemoteHomeAssistantStrings.keys.contains(key), "\(key)") }
    }
}
