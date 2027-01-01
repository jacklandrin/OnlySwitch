import Extensions
import Foundation

/// How an entity looks in every list.
extension HomeAssistantEntity {
    /// The state in words. A scene or button has a time as its state, which says nothing here.
    var stateText: String? {
        if control == .run || control == .press, state != .unavailable { return nil }
        if let key = HomeAssistantStrings.key(for: state) { return key.localized() }
        guard case let .other(value) = state else { return nil }
        return displayValue(value, locale: .current)
    }

    var symbolName: String {
        switch id.domain {
        case "light": state == .on ? "lightbulb.fill" : "lightbulb"
        case "switch", "input_boolean": "power"
        case "fan": "fan"
        case "scene": "theatermasks"
        case "script": "scroll"
        case "button": "button.programmable"
        case "lock": "lock"
        case "sensor", "binary_sensor": "sensor"
        default: "circle.grid.2x2"
        }
    }
}
