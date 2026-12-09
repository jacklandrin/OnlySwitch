import Foundation

/// Parses `AirPodsSwitch.currentInfo()` (numbers in case, left, right order; negative = unavailable).
public enum OnlyControlAirPodsBattery {
    public enum Component: Int, CaseIterable, Sendable { case left, right, `case` }

    public struct Level: Equatable, Sendable, Identifiable {
        public var id: Component { component }
        public let component: Component
        public let fraction: Double
        public init(component: Component, fraction: Double) { self.component = component; self.fraction = fraction }
    }

    public static func parse(_ info: String) -> [Level] {
        let numbers = info
            .split(whereSeparator: { !($0.isASCII && $0.isNumber) && $0 != "-" })
            .compactMap { Int($0) }
        let sourceOrder: [Component] = [.case, .left, .right]
        let levels = zip(sourceOrder, numbers).compactMap { component, value -> Level? in
            value < 0 ? nil : Level(component: component, fraction: Double(min(value, 100)) / 100)
        }
        return levels.sorted { $0.component.rawValue < $1.component.rawValue }
    }
}
