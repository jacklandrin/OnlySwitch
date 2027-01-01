import Foundation
import Testing
@testable import HomeAssistant

struct HomeAssistantLocalizationTests {
    private typealias Strings = [String: [String: Any]]

    private static let languages = [
        "cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko",
        "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant",
    ]
    private static let localNetworkText =
        "Only Switch uses your local network to connect to OnlyRemote on your iPhone or iPad and to your Home Assistant server."

    private static func strings(_ catalog: String) throws -> Strings {
        let repository = URL(filePath: #filePath)
            .deletingLastPathComponent() // HomeAssistantLocalizationTests.swift
            .deletingLastPathComponent() // HomeAssistantTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Modules
        let data = try Data(contentsOf: repository.appending(path: "Localization/\(catalog).xcstrings"))
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(root["strings"] as? Strings)
    }

    /// The translated value per language. Records what is missing.
    private static func translations(of key: String, in strings: Strings) -> [String: String] {
        guard let localizations = strings[key]?["localizations"] as? [String: [String: Any]] else {
            Issue.record("Missing string: \(key)")
            return [:]
        }
        var values: [String: String] = [:]
        for language in languages {
            let unit = localizations[language]?["stringUnit"] as? [String: String]
            #expect(unit?["state"] == "translated", "Not translated into \(language): \(key)")
            let value = unit?["value"] ?? ""
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty in \(language): \(key)")
            values[language] = value
        }
        return values
    }

    /// `%1$@` counts as `%@`.
    private static func placeholders(_ text: String) -> [String] {
        text.matches(of: /%(?:\d+\$)?(@|lld)/).map { String($0.1) }.sorted()
    }

    @Test func keysAreListedOnce() {
        #expect(Set(HomeAssistantStrings.keys).count == HomeAssistantStrings.keys.count)
    }

    @Test func everyKeyIsTranslatedIntoEveryLanguage() throws {
        let strings = try Self.strings("Localizable")
        for key in HomeAssistantStrings.keys {
            for (language, value) in Self.translations(of: key, in: strings) where !value.isEmpty {
                #expect(
                    Self.placeholders(value) == Self.placeholders(key), "Placeholders differ in \(language): \(key)"
                )
            }
        }
    }

    /// Keys that only name a text must not be shown themselves.
    @Test func stateKeysAreNotShownAsText() throws {
        let strings = try Self.strings("Localizable")
        for key in HomeAssistantStrings.keys where key.hasPrefix("Home Assistant State ") {
            for (language, value) in Self.translations(of: key, in: strings) {
                #expect(!value.contains("State "), "\(language): \(key)")
            }
        }
    }

    @Test func theLocalNetworkTextNamesBothUses() throws {
        let values = Self.translations(
            of: "NSLocalNetworkUsageDescription", in: try Self.strings("InfoPlist")
        )
        #expect(values["en"] == Self.localNetworkText)
        for (language, value) in values {
            #expect(value.contains("OnlyRemote"), "\(language)")
            #expect(value.contains("Home Assistant"), "\(language)")
            #expect(language == "en" || value != Self.localNetworkText, "English text in \(language)")
        }
    }

    // MARK: - Choice of texts

    private func expectListed(_ keys: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        let unlisted = Set(keys).subtracting(HomeAssistantStrings.keys)
        #expect(unlisted.isEmpty, "Not in HomeAssistantStrings.keys: \(unlisted)", sourceLocation: sourceLocation)
    }

    @Test func everyConnectionFailureHasItsOwnText() {
        let failures: [HomeAssistantFailure] = [
            .unreachable, .certificate, .notHomeAssistant, .messageTooLarge, .protocolError, .credentialUnavailable,
        ]
        let keys = failures.map { HomeAssistantStrings.key(for: $0) }
        #expect(Set(keys).count == failures.count)
        expectListed(keys)
    }

    @Test func everyAddressErrorHasItsOwnText() {
        let errors: [HomeAssistantAddressError] = [.empty, .unsupportedScheme, .userInfoNotAllowed, .invalid]
        let keys = errors.map { HomeAssistantStrings.key(for: $0) }
        #expect(Set(keys).count == errors.count)
        expectListed(keys)
    }

    @Test func commandErrorsHaveATextThatDoesNotShowTheCode() {
        let errors: [HomeAssistantCommandError] = [
            .notSupported, .invalidValue, .unavailable, .notConnected, .unconfirmed, .rejected(code: "unauthorized"),
        ]
        expectListed(errors.map { HomeAssistantStrings.key(for: $0) })
        #expect(HomeAssistantStrings.key(for: .unconfirmed) == "Not confirmed. Check the device.")
        #expect(HomeAssistantStrings.key(for: .notConnected) == "Home Assistant is offline")
    }

    @Test func theTabExplainsWhyItIsEmpty() {
        #expect(HomeAssistantStrings.key(for: .noneSelected) == "No devices selected")
        #expect(HomeAssistantStrings.key(for: .noneFound) == "No devices found")
        // "Choose Devices" is the button below both.
        expectListed(["No devices selected", "No devices found", "Choose Devices"])
    }

    @Test(arguments: [
        ("on", "Home Assistant State On"), ("off", "Home Assistant State Off"), ("unavailable", "Unavailable"),
        ("unknown", "Home Assistant State Unknown"), ("open", "Home Assistant State Open"),
        ("closed", "Home Assistant State Closed"), ("locked", "Home Assistant State Locked"),
        ("unlocked", "Home Assistant State Unlocked"), ("home", "Home Assistant State Home"),
        ("not_home", "Home Assistant State Away"), ("21.5", nil), ("heat_cool", nil), ("", nil),
    ])
    func commonStatesAreTranslated(state: String, key: String?) {
        #expect(HomeAssistantStrings.key(for: HomeAssistantStateValue(rawValue: state)) == key)
    }
}
