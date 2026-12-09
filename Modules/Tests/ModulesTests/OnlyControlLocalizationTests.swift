#if os(macOS)
import Foundation
import Testing
@testable import OnlyControl

struct OnlyControlLocalizationTests {
    private static let languages = [
        "cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko",
        "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant",
    ]

    private func loadCatalogStrings() throws -> [String: [String: Any]] {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // OnlyControlLocalizationTests.swift
            .deletingLastPathComponent() // ModulesTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Modules
        let data = try Data(contentsOf: repository.appendingPathComponent("Localization/Localizable.xcstrings"))
        let catalog = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(catalog["strings"] as? [String: [String: Any]])
    }

    @Test func keyListHasNoDuplicates() {
        #expect(Set(OnlyControlStrings.keys).count == OnlyControlStrings.keys.count)
    }

    @Test func keyListCoversTitlesUsedByTheLayoutDomain() {
        let keys = Set(OnlyControlStrings.keys)
        for size in OnlyControlModuleSize.allCases {
            #expect(keys.contains(size.titleKey), "Size title \(size.titleKey) is not in OnlyControlStrings.keys")
        }
        // "Controls" and "Sound Mixer"/"Brightness" are existing keys; the new category titles must be listed.
        for key in ["Media", "Agent Usage", "System Status", "System Volume", "AirPods battery levels"] {
            #expect(keys.contains(key), "\(key) is not in OnlyControlStrings.keys")
        }
    }

    @Test func allNewOnlyControlStringsAreTranslatedInEverySupportedLanguage() throws {
        let strings = try loadCatalogStrings()
        for key in OnlyControlStrings.keys {
            let entry = try #require(strings[key], "Missing Only Control string: \(key)")
            let localizations = try #require(entry["localizations"] as? [String: [String: Any]])
            for language in Self.languages {
                let localization = try #require(localizations[language], "Missing \(language) translation: \(key)")
                let unit = try #require(localization["stringUnit"] as? [String: String])
                #expect(unit["state"] == "translated", "Untranslated \(language) string: \(key)")
                let value = try #require(unit["value"])
                #expect(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                for specifier in ["@", "lld"] {
                    let count = key.components(separatedBy: "%\(specifier)").count - 1
                    if count == 1 {
                        #expect(
                            value.contains("%\(specifier)") || value.contains("%1$\(specifier)"),
                            "\(language) translation of \(key) drops %\(specifier)"
                        )
                    } else if count > 1 {
                        for position in 1...count {
                            #expect(
                                value.contains("%\(position)$\(specifier)"),
                                "\(language) translation of \(key) drops %\(position)$\(specifier)"
                            )
                        }
                    }
                }
            }
        }
    }
}
#endif
