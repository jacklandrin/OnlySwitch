import Foundation
import SystemMonitor

struct StoredSystemMonitorPreferences: Codable {
    static let currentVersion = 1

    let version: Int
    let historyPointCount: Int
    let preferences: SystemMonitorPreferences
    /// The panel item was offered to these preferences. `nil` in data written before the battery metric existed.
    let isBatteryIntroduced: Bool?

    init(preferences: SystemMonitorPreferences, isBatteryIntroduced: Bool) {
        self.version = Self.currentVersion
        self.historyPointCount = SystemMonitorHistory.maximumSampleCount
        self.preferences = preferences
        self.isBatteryIntroduced = isBatteryIntroduced
    }
}
