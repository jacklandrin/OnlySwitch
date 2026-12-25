import Foundation

/// The internal battery of a Mac. Never a UPS or an accessory.
public struct SystemMonitorBattery: Codable, Equatable, Sendable {
    public enum State: String, Codable, Equatable, Sendable {
        case charging
        case discharging
        case full
        /// On external power without charging, for example held by Optimized Battery Charging.
        case pluggedIn
        case unknown

        /// A state added later must not fail the snapshot: that would close the remote session.
        public init(from decoder: any Decoder) throws {
            let rawValue = try decoder.singleValueContainer().decode(String.self)
            self = Self(rawValue: rawValue) ?? .unknown
        }
    }

    public static let lowCharge = 0.1
    /// Longer estimates are sentinels (65535) or noise.
    static let maximumMinutes = 48 * 60

    /// 0...1
    public let charge: Double
    public let state: State
    /// Until empty while discharging, until full while charging; otherwise, or while macOS is still calculating, `nil`.
    public let minutesRemaining: Int?

    public init(charge: Double, state: State, minutesRemaining: Int? = nil) {
        self.charge = charge.isFinite ? min(max(charge, 0), 1) : 0
        self.state = state
        let hasEstimate = state == .charging || state == .discharging
        self.minutesRemaining = minutesRemaining.flatMap {
            hasEstimate && (1 ... Self.maximumMinutes).contains($0) ? $0 : nil
        }
    }

    private enum CodingKeys: String, CodingKey { case charge, state, minutesRemaining }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            charge: try container.decode(Double.self, forKey: .charge),
            state: try container.decode(State.self, forKey: .state),
            minutesRemaining: try container.decodeIfPresent(Int.self, forKey: .minutesRemaining)
        )
    }

    /// Low is bad, but only while the charge is falling.
    public var isLow: Bool { state == .discharging && charge <= Self.lowCharge }

    /// Localization key in both app catalogs; `nil` when there is nothing certain to say.
    public var stateTitleKey: String? {
        switch state {
        case .charging: "Charging"
        case .discharging: "On Battery"
        case .full: "Charged"
        case .pluggedIn: "Not Charging"
        case .unknown: nil
        }
    }

    public var symbolName: String {
        if state == .charging { return "battery.100percent.bolt" }
        return switch charge {
        case ..<0.125: "battery.0percent"
        case ..<0.375: "battery.25percent"
        case ..<0.625: "battery.50percent"
        case ..<0.875: "battery.75percent"
        default: "battery.100percent"
        }
    }

    /// For example "2h 35m".
    public func durationText(locale: Locale) -> String? {
        minutesRemaining.map {
            Duration.seconds($0 * 60).formatted(
                .units(allowed: [.hours, .minutes], width: .narrow).locale(locale)
            )
        }
    }
}
