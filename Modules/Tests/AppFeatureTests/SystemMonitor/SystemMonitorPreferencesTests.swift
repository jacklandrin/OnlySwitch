import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

@Suite(.serialized)
struct SystemMonitorPreferencesTests {
    @Test
    func legacyPreferencesDecodeWithCompactModeDisabled() throws {
        let data = Data(#"{"enabledPanelMetrics":["cpu","memory"],"menuBarMetrics":["network"],"refreshInterval":2}"#.utf8)
        let preferences = try JSONDecoder().decode(SystemMonitorPreferences.self, from: data)

        #expect(preferences.isCompactMode == false)
        #expect(preferences.enabledPanelMetrics == [.cpu, .memory])
        #expect(preferences.menuBarMetrics == [.network])
        #expect(preferences.refreshInterval == 2)
    }

    @Test
    @MainActor
    func invalidIntervalFallsBackToOneSecond() {
        let defaults = UserDefaults.standard
        let key = UserDefaults.Key.systemMonitorPreferences
        let original = defaults.object(forKey: key)
        defer {
            if let original {
                defaults.set(original, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        defaults.set(Data("malformed".utf8), forKey: key)

        #expect(SystemMonitorPreferences(refreshInterval: 0).refreshInterval == 1)
        #expect(Preferences.shared.systemMonitorPreferences.refreshInterval == 1)
    }

    @Test
    @MainActor
    func preferencesRoundTripAndPublishChanges() throws {
        let defaults = UserDefaults.standard
        let key = UserDefaults.Key.systemMonitorPreferences
        let original = defaults.object(forKey: key)
        defer {
            if let original {
                defaults.set(original, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        var received: SystemMonitorPreferences?
        let observer = NotificationCenter.default.addObserver(
            forName: .systemMonitorPreferencesChanged,
            object: nil,
            queue: .main
        ) { notification in
            received = notification.object as? SystemMonitorPreferences
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        let expected = SystemMonitorPreferences(
            enabledPanelMetrics: [.cpu, .memory, .network],
            menuBarMetrics: [.cpu, .network],
            refreshInterval: 2,
            isCompactMode: true
        )
        Preferences.shared.systemMonitorPreferences = expected

        #expect(Preferences.shared.systemMonitorPreferences == expected)
        #expect(received == expected)

        let data = try #require(defaults.data(forKey: key))
        let stored = try JSONDecoder().decode(StoredSystemMonitorPreferences.self, from: data)
        #expect(stored.version == StoredSystemMonitorPreferences.currentVersion)
        #expect(stored.historyPointCount == SystemMonitorHistory.maximumSampleCount)
        #expect(stored.preferences == expected)
    }

    @Test
    @MainActor
    func settingsBindingsPreserveCompactModeAndMetricChoices() {
        let defaults = UserDefaults.standard
        let key = UserDefaults.Key.systemMonitorPreferences
        let original = defaults.object(forKey: key)
        defer {
            if let original {
                defaults.set(original, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let viewModel = SystemMonitorSettingsViewModel(preferences: .init(
            enabledPanelMetrics: [.cpu, .network],
            menuBarMetrics: [.network],
            refreshInterval: 3
        ))
        viewModel.compactModeBinding.wrappedValue = true
        #expect(Preferences.shared.systemMonitorPreferences.isCompactMode)
        #expect(viewModel.preferences.enabledPanelMetrics == [.cpu, .network])
        #expect(viewModel.preferences.menuBarMetrics == [.network])

        viewModel.panelMetricBinding(for: .memory).wrappedValue = true
        viewModel.menuBarMetricBinding(for: .cpu).wrappedValue = true
        #expect(Preferences.shared.systemMonitorPreferences.isCompactMode)
        #expect(Preferences.shared.systemMonitorPreferences.enabledPanelMetrics == [.cpu, .memory, .network])
        #expect(Preferences.shared.systemMonitorPreferences.menuBarMetrics == [.cpu, .network])
        #expect(Preferences.shared.systemMonitorPreferences.refreshInterval == 3)

        viewModel.compactModeBinding.wrappedValue = false
        #expect(Preferences.shared.systemMonitorPreferences.isCompactMode == false)
        #expect(Preferences.shared.systemMonitorPreferences.enabledPanelMetrics == [.cpu, .memory, .network])
    }

    @Test
    @MainActor
    func settingsOfferBatteryOnlyWithABattery() {
        #expect(SystemMonitorSettingsViewModel(preferences: .init(), hasInternalBattery: true).offeredMetrics == SystemMonitorMetric.allCases)
        #expect(SystemMonitorSettingsViewModel(preferences: .init(), hasInternalBattery: false).offeredMetrics
            == [.cpu, .gpu, .memory, .disk, .network])
        #expect(SystemMonitorPreferences().menuBarMetrics.isEmpty)
    }

    private func makeDefaults(_ json: String? = nil) -> UserDefaults {
        let defaults = InMemoryDefaults()
        if let json { defaults.set(Data(json.utf8), forKey: UserDefaults.Key.systemMonitorPreferences) }
        return defaults
    }

    private static let legacy = #"{"version":1,"historyPointCount":60,"preferences":{"enabledPanelMetrics":["cpu"],"menuBarMetrics":["disk"],"refreshInterval":2,"isCompactMode":true}}"#

    @Test func upgradeEnablesTheBatteryOnceAndKeepsEverythingElse() {
        let store = SystemMonitorPreferencesStore(defaults: makeDefaults(Self.legacy), hasInternalBattery: { true })
        var preferences = store.load()
        #expect(preferences == .init(enabledPanelMetrics: [.cpu, .battery], menuBarMetrics: [.disk], refreshInterval: 2, isCompactMode: true))

        preferences.enabledPanelMetrics.remove(.battery)
        store.save(preferences)
        #expect(store.load().enabledPanelMetrics == [.cpu])
    }

    @Test func aDesktopWaitsUntilThePreferencesReachALaptop() {
        let defaults = makeDefaults(Self.legacy)
        let desktop = SystemMonitorPreferencesStore(defaults: defaults, hasInternalBattery: { false })
        #expect(desktop.load().enabledPanelMetrics == [.cpu])
        desktop.save(desktop.load())
        let laptop = SystemMonitorPreferencesStore(defaults: defaults, hasInternalBattery: { true })
        #expect(laptop.load().enabledPanelMetrics == [.cpu, .battery])
    }

    @Test func aDesktopKeepsTheLaptopsChoice() {
        let defaults = makeDefaults()
        SystemMonitorPreferencesStore(defaults: defaults, hasInternalBattery: { true }).save(.init(enabledPanelMetrics: [.cpu]))
        SystemMonitorPreferencesStore(defaults: defaults, hasInternalBattery: { false }).save(.init(enabledPanelMetrics: [.gpu]))
        #expect(SystemMonitorPreferencesStore(defaults: defaults, hasInternalBattery: { true }).load().enabledPanelMetrics == [.gpu])
    }

    @Test func freshAndMalformedPreferencesUseTheDefaults() {
        for json in [nil, "malformed"] {
            let store = SystemMonitorPreferencesStore(defaults: makeDefaults(json), hasInternalBattery: { true })
            #expect(store.load() == SystemMonitorPreferences())
        }
    }
}

/// Holds what the store reads and writes. A throwaway suite would leave a plist in ~/Library/Preferences,
/// even after `removePersistentDomain(forName:)`.
private final class InMemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]

    override func data(forKey defaultName: String) -> Data? { values[defaultName] as? Data }
    override func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value }
}
