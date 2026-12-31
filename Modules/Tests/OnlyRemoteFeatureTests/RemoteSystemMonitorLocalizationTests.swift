import Foundation
import Testing

struct RemoteSystemMonitorLocalizationTests {
    private static let languages = ["cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl",
                                    "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant"]

    /// Keys the tiles add to the remote catalog by hand.
    private static let newKeys = [
        "Usage history", "Download history", "Upload history", "Memory usage history",
        "No process details available", "%@ / %@",
        "%d dBm", "Temperature", "Model", "Physical Cores",
    ]

    @Test(arguments: newKeys)
    func tileStringIsTranslatedInEveryLanguage(key: String) throws {
        let entry = try #require(try catalog()[key] as? [String: Any], "missing key \(key)")
        #expect(entry["extractionState"] as? String == "manual", "\(key) extractionState")
        let localizations = try #require(entry["localizations"] as? [String: Any], "no localizations for \(key)")

        for language in Self.languages {
            let unit = (localizations[language] as? [String: Any])?["stringUnit"] as? [String: Any]
            let value = unit?["value"] as? String ?? ""
            #expect(unit?["state"] as? String == "translated", "\(key) [\(language)]")
            #expect(value.isEmpty == false, "\(key) [\(language)] empty")
            #expect(specifierCount(value) == specifierCount(key), "\(key) [\(language)] format specifiers")
        }
    }

    /// Counts both plain (`%@`, `%d`) and positional (`%1$@`) specifiers.
    private func specifierCount(_ text: String) -> Int {
        text.matches(of: #/%(?:\d+\$)?[@d]/#).count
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
