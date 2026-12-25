import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

struct SystemMonitorBatteryPresentationTests {
    private let english = Locale(identifier: "en_US")

    @Test(arguments: [
        (SystemMonitorBattery(charge: 0.8, state: .discharging, minutesRemaining: 155), "On Battery · 2h 35m remaining", "2h 35m"),
        (.init(charge: 0.8, state: .charging, minutesRemaining: 80), "Charging · 1h 20m until full", "1h 20m"),
        (.init(charge: 0.8, state: .charging, minutesRemaining: -1), "Charging", "Charging"),
        (.init(charge: 1, state: .full), "Charged", "Charged"),
        (.init(charge: 0.8, state: .pluggedIn), "Not Charging", "Not Charging"),
    ])
    func describesStateAndTime(battery: SystemMonitorBattery, detail: String, compact: String) {
        #expect(SystemMonitorBatteryPresentation.detail(battery, locale: english) == detail)
        #expect(SystemMonitorBatteryPresentation.compactDetail(battery, locale: english) == compact)
    }

    @Test func anUnknownStateSaysNothing() {
        let battery = SystemMonitorBattery(charge: 0.8, state: .unknown)
        #expect(SystemMonitorBatteryPresentation.detail(battery, locale: english) == nil)
        #expect(SystemMonitorBatteryPresentation.compactDetail(battery, locale: english) == nil)
    }
}
