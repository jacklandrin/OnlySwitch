import Foundation
import IOKit.ps
import SystemMonitor
import Testing
@testable import AppFeature

struct MacBatteryReaderTests {
    /// Also used by the collector tests.
    static func source(
        type: String = kIOPSInternalBatteryType, isPresent: Bool = true, charge: Int? = 80,
        power: String = kIOPSBatteryPowerValue, isCharging: Bool = false, isCharged: Bool = false,
        toEmpty: Int = 0, toFull: Int = 0
    ) -> [String: Any] {
        var source: [String: Any] = [
            kIOPSTypeKey: type, kIOPSIsPresentKey: isPresent, kIOPSMaxCapacityKey: 100,
            kIOPSPowerSourceStateKey: power, kIOPSIsChargingKey: isCharging, kIOPSIsChargedKey: isCharged,
            kIOPSTimeToEmptyKey: toEmpty, kIOPSTimeToFullChargeKey: toFull,
        ]
        source[kIOPSCurrentCapacityKey] = charge
        return source
    }

    @Test func mapsEveryState() {
        #expect(MacBatteryReader { [Self.source(toEmpty: 155)] }.read()
            == .available(.init(charge: 0.8, state: .discharging, minutesRemaining: 155)))
        #expect(MacBatteryReader { [Self.source(power: kIOPSACPowerValue, isCharging: true, toFull: 80)] }.read()
            == .available(.init(charge: 0.8, state: .charging, minutesRemaining: 80)))
        #expect(MacBatteryReader { [Self.source(charge: 100, power: kIOPSACPowerValue, isCharged: true)] }.read()
            == .available(.init(charge: 1, state: .full)))
        #expect(MacBatteryReader { [Self.source(power: kIOPSACPowerValue, toEmpty: 155)] }.read()
            == .available(.init(charge: 0.8, state: .pluggedIn)))
    }

    @Test func aTimeStillBeingCalculatedIsUnknown() {
        #expect(MacBatteryReader { [Self.source(toEmpty: -1)] }.read()?.value?.minutesRemaining == nil)
    }

    @Test func onlyAPresentInternalBatteryCounts() {
        for sources in [[], [Self.source(type: kIOPSUPSType)], [Self.source(isPresent: false)]] as [[[String: Any]]] {
            nonisolated(unsafe) let sources = sources
            let reader = MacBatteryReader { sources }
            #expect(reader.read() == nil)
            #expect(reader.hasInternalBattery() == false)
        }
        let both = MacBatteryReader { [Self.source(type: kIOPSUPSType, charge: 5), Self.source()] }
        #expect(both.read()?.value?.charge == 0.8)
        #expect(both.hasInternalBattery())
    }

    @Test func failuresAreUnavailableOnlyWhenABatteryIsKnown() {
        #expect(MacBatteryReader { [Self.source(charge: nil)] }.read() == .unavailable)
        #expect(MacBatteryReader { nil }.read() == nil)
        #expect(MacBatteryReader { nil }.read(isBatteryKnown: true) == .unavailable)
    }
}
