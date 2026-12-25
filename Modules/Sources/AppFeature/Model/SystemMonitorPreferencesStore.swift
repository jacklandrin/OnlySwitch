import Extensions
import Foundation
import SystemMonitor

/// Persists System Monitor preferences and enables the battery item once on a Mac that has a battery.
struct SystemMonitorPreferencesStore {
    let defaults: UserDefaults
    let hasInternalBattery: () -> Bool

    /// Malformed or incompatible values are replaced by the defaults.
    func load() -> SystemMonitorPreferences {
        guard let stored else {
            let preferences = SystemMonitorPreferences()
            save(preferences)
            return preferences
        }
        guard stored.isBatteryIntroduced != true, hasInternalBattery() else { return stored.preferences }
        var preferences = stored.preferences
        preferences.enabledPanelMetrics.insert(.battery)
        write(preferences, isBatteryIntroduced: true)
        return preferences
    }

    func save(_ preferences: SystemMonitorPreferences) {
        write(preferences, isBatteryIntroduced: stored?.isBatteryIntroduced == true || hasInternalBattery())
    }

    private var stored: StoredSystemMonitorPreferences? {
        guard let data = defaults.data(forKey: UserDefaults.Key.systemMonitorPreferences),
              let stored = try? JSONDecoder().decode(StoredSystemMonitorPreferences.self, from: data),
              stored.version == StoredSystemMonitorPreferences.currentVersion,
              stored.historyPointCount == SystemMonitorHistory.maximumSampleCount else { return nil }
        return stored
    }

    private func write(_ preferences: SystemMonitorPreferences, isBatteryIntroduced: Bool) {
        let stored = StoredSystemMonitorPreferences(preferences: preferences, isBatteryIntroduced: isBatteryIntroduced)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: UserDefaults.Key.systemMonitorPreferences)
    }
}
