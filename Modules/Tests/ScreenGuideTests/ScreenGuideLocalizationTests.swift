import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideLocalizationTests {
    private static let languages = [
        "cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant",
    ]

    private func strings(_ catalog: String) throws -> [String: [String: Any]] {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("Localization/\(catalog).xcstrings"))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(json["strings"] as? [String: [String: Any]])
    }

    private func value(_ entry: [String: Any]?, _ language: String) -> String? {
        let localizations = entry?["localizations"] as? [String: [String: Any]]
        let unit = localizations?[language]?["stringUnit"] as? [String: String]
        return unit?["state"] == "translated" ? unit?["value"] : nil
    }

    @Test func everyKeyIsTranslated() throws {
        let strings = try strings("Localizable")
        for key in ScreenGuideStrings.keys {
            for language in Self.languages {
                let text = value(strings[key], language)
                #expect(text?.isEmpty == false, "Missing \(language): \(key)")
                if key.contains("%@") { #expect(text?.contains("%@") == true, "\(language) drops %@: \(key)") }
            }
        }
    }

    @Test func everyFailureHasACatalogMessage() {
        let used = ScreenGuideFailure.allCases.map(\.messageKey) + ScreenGuideVoiceFailure.allCases.map(\.messageKey)
            + ScreenGuideActionOutcome.allCases.map(\.messageKey)
        for key in used { #expect(ScreenGuideStrings.keys.contains(key)) }
    }

    @Test func theMicrophoneReasonIsTranslated() throws {
        let entry = try strings("InfoPlist")["NSMicrophoneUsageDescription"]
        #expect(value(entry, "en") == "OnlySwitch listens only while you hold the Screen Guide talk shortcut. Speech is recognized on this Mac.")
        for language in Self.languages {
            #expect(value(entry, language)?.contains("Screen Guide") == true, "Missing \(language) reason")
        }
    }

    @Test func theConsentTextNamesTheSwitches() throws {
        let text = value(try strings("Localizable")["Screen Guide Consent Message %@"], "en")
        #expect(text?.contains("switches") == true)
    }

    @Test func theScreenCaptureReasonCoversTheApp() throws {
        let entry = try strings("InfoPlist")["NSScreenCaptureUsageDescription"]
        #expect(value(entry, "en") == "OnlySwitch captures windows for Dock previews, menu bar icons and the questions you ask Screen Guide.")
        for language in Self.languages {
            #expect(value(entry, language)?.contains("Screen Guide") == true, "Outdated \(language) reason")
        }
    }
}
