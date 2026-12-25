import Foundation
import IOKit.ps
import SystemMonitor

/// Reads the internal battery through the public power source API.
struct MacBatteryReader: Sendable {
    /// One description per power source; `nil` when macOS could not provide the list.
    var powerSources: @Sendable () -> [[String: Any]]?

    static let live = Self {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        // The description belongs to `info` (get rule), so it is not released here.
        return sources.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
    }

    func hasInternalBattery() -> Bool {
        powerSources().flatMap(Self.internalBattery) != nil
    }

    /// `nil` when there is no battery. A failed read counts as unavailable only on a Mac known to have one.
    func read(isBatteryKnown: Bool = false) -> MetricAvailability<SystemMonitorBattery>? {
        guard let sources = powerSources() else { return isBatteryKnown ? .unavailable : nil }
        guard let source = Self.internalBattery(in: sources) else { return nil }
        return Self.battery(from: source).map(MetricAvailability.available) ?? .unavailable
    }

    private static func internalBattery(in sources: [[String: Any]]) -> [String: Any]? {
        sources.first {
            $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
                && $0[kIOPSIsPresentKey] as? Bool != false
        }
    }

    private static func battery(from source: [String: Any]) -> SystemMonitorBattery? {
        guard let current = source[kIOPSCurrentCapacityKey] as? Int,
              let maximum = source[kIOPSMaxCapacityKey] as? Int, maximum > 0, current >= 0 else { return nil }
        let state = state(of: source)
        let minutes: Int? = switch state {
        case .charging: source[kIOPSTimeToFullChargeKey] as? Int
        case .discharging: source[kIOPSTimeToEmptyKey] as? Int
        case .full, .pluggedIn, .unknown: nil
        }
        return SystemMonitorBattery(
            charge: Double(current) / Double(maximum), state: state, minutesRemaining: minutes
        )
    }

    private static func state(of source: [String: Any]) -> SystemMonitorBattery.State {
        switch source[kIOPSPowerSourceStateKey] as? String {
        case kIOPSBatteryPowerValue: .discharging
        case kIOPSACPowerValue:
            if source[kIOPSIsChargedKey] as? Bool == true { .full }
            else if source[kIOPSIsChargingKey] as? Bool == true { .charging }
            else { .pluggedIn }
        default: .unknown
        }
    }
}
