import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

struct SystemMonitorLocalizationTests {
    @Test(arguments: [
        (SystemMonitorMetric.cpu, "CPU"),
        (.gpu, "GPU"),
        (.memory, "Memory"),
        (.disk, "Disk"),
        (.network, "Network"),
        (.battery, "Battery"),
    ])
    func metricDisplayTitleKeysUseCanonicalLocalizableCatalogKeys(
        metric: SystemMonitorMetric,
        expectedKey: String
    ) {
        #expect(metric.displayTitleKey == expectedKey)
        #expect(metric.displayTitleKey.localized().isEmpty == false)
    }

    @Test(arguments: ["Localization/Localizable.xcstrings", "OnlySwitchRemote/Localizable.xcstrings"])
    func hardwareDetailStringsAreTranslatedInEveryLanguage(catalogPath: String) throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // SystemMonitor
            .deletingLastPathComponent()   // AppFeatureTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // Modules
            .deletingLastPathComponent()   // repo root
        let data = try Data(contentsOf: repository.appending(path: catalogPath))
        let catalog = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let languages = ["cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl",
                         "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant"]
        let keys = ["Renderer", "Tiler", "GPU Memory",
                    "Super Cores", "Performance Cores", "Efficiency Cores", "Cores"]
        for key in keys {
            let localizations = strings[key]?["localizations"] as? [String: [String: Any]] ?? [:]
            for language in languages {
                let unit = localizations[language]?["stringUnit"] as? [String: String]
                #expect(unit?["state"] == "translated", "\(key) [\(language)]")
                #expect((unit?["value"] ?? "").isEmpty == false, "\(key) [\(language)] empty")
            }
        }
    }

    @Test
    @MainActor
    func networkIndicatorAccessibilityDescribesDownloadBeforeUpload() {
        let snapshot = SystemMonitorSnapshot(
            timestamp: Date(timeIntervalSince1970: 1),
            network: .available(.init(
                totalDownloadedBytes: 0,
                totalUploadedBytes: 0,
                downloadBytesPerSecond: 1_536,
                uploadBytesPerSecond: 2_048
            ))
        )

        let presentation = SystemMonitorStatusItemController.presentation(
            for: .network,
            snapshot: snapshot
        )

        #expect(presentation.accessibilityLabel == "Network download 2 KB/s, upload 2 KB/s")
    }
}
