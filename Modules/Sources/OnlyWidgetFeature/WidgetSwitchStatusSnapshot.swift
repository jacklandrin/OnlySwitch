import Foundation

public enum WidgetSwitchState: String, Codable, Sendable {
    case on, off, unknown

    public init(_ isOn: Bool?) {
        self = isOn.map { $0 ? .on : .off } ?? .unknown
    }
}

public struct WidgetSwitchStatusSnapshot: Codable, Sendable {
    public var states: [String: WidgetSwitchState]
    public var updatedAt: Date

    public init(states: [String: WidgetSwitchState], updatedAt: Date) {
        self.states = states
        self.updatedAt = updatedAt
    }

    public var expiresAt: Date { updatedAt.addingTimeInterval(3_600) }

    public func state(for id: String, at date: Date) -> WidgetSwitchState {
        guard date < expiresAt else { return .unknown }
        return states[id] ?? .unknown
    }
}
