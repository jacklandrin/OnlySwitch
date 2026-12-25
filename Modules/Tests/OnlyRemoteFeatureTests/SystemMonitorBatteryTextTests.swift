import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct SystemMonitorBatteryTextTests {
    private let english = Locale(identifier: "en_US")

    @Test func describesStateAndTime() {
        #expect(SystemMonitorBattery(charge: 0.8, state: .discharging, minutesRemaining: 155).detailText(locale: english) == "On Battery · 2h 35m remaining")
        #expect(SystemMonitorBattery(charge: 0.8, state: .charging, minutesRemaining: 80).detailText(locale: english) == "Charging · 1h 20m until full")
        #expect(SystemMonitorBattery(charge: 0.8, state: .charging, minutesRemaining: -1).detailText(locale: english) == "Charging")
        #expect(SystemMonitorBattery(charge: 0.8, state: .unknown).detailText(locale: english) == nil)
    }
}
