import Foundation
import RemoteCore

/// The review demo's home: two areas with a dimmable light, a switch, a scene, two sensors and a device that is
/// unavailable. All are ticked.
struct RemoteReviewDemoHomeAssistant: Equatable, Sendable {
    private(set) var entities: [RemoteHomeAssistantEntity] = [
        .demo("light.floor_lamp", "Floor Lamp", state: "on", area: "Living Room", symbol: "lightbulb.fill",
              control: .dimmableLight, brightness: 60),
        .demo("scene.movie_night", "Movie Night", state: "unknown", area: "Living Room", symbol: "theatermasks",
              control: .run),
        .demo("sensor.living_room_temperature", "Temperature", state: "21.5", area: "Living Room",
              device: "Climate Sensor", symbol: "sensor", control: .readOnly, unit: "°C"),
        .demo("switch.coffee_maker", "Coffee Maker", state: "off", area: "Office", symbol: "power", control: .toggle),
        .demo("switch.desk_fan", "Desk Fan", state: "unavailable", area: "Office", symbol: "power", control: .toggle),
        .demo("sensor.office_humidity", "Humidity", state: "48", area: "Office", device: "Climate Sensor",
              symbol: "sensor", control: .readOnly, unit: "%"),
    ]
    /// The running subscription.
    var subscription: RemoteHomeAssistantSubscription?
    /// What a light comes back with when it is turned on again.
    private var lastBrightness: [String: Int] = [:]

    /// What the Mac would send for a subscription. `nil` for the scope `.none`.
    func snapshot(for subscription: RemoteHomeAssistantSubscription) -> RemoteHomeAssistantSnapshot? {
        let scope = subscription.scope
        guard scope.isEmpty == false else { return nil }
        let requested = Set(scope.entityIDs)
        return .init(
            subscriptionID: subscription.id,
            status: .connected,
            entities: entities.filter { requested.contains($0.id) || (scope.includesSelected && $0.isSelected) }
        )
    }

    /// Changes the home, with the same refusals as the Mac.
    mutating func perform(_ command: RemoteHomeAssistantCommand) -> RemoteHomeAssistantCommandResult {
        func result(_ failure: RemoteHomeAssistantCommandResult.Failure?) -> RemoteHomeAssistantCommandResult {
            .init(requestID: command.requestID, failure: failure)
        }
        guard let index = entities.firstIndex(where: { $0.id == command.entityID }) else { return result(.notFound) }
        let entity = entities[index]
        let isLight = entity.control == .dimmableLight
        let isSwitch = isLight || entity.control == .toggle
        switch command.action {
        case .turnOn where isSwitch, .turnOff where isSwitch: break
        case .setBrightness where isLight: break
        case .run where entity.control == .run: break
        case .press where entity.control == .press: break
        default: return result(.notSupported)
        }
        guard entity.canOperate else { return result(.unavailable) }

        var state = entity.state
        var brightness = entity.brightness
        switch command.action {
        case .turnOn:
            state = "on"
            if isLight { brightness = lastBrightness[entity.id] ?? 80 }
        case .turnOff:
            state = "off"
        case let .setBrightness(percent, _):
            state = percent > 0 ? "on" : "off"
            brightness = percent
        case .run, .press, .unsupported:
            break
        }
        if isLight, state == "off" {
            if let value = entity.brightness, value > 0 { lastBrightness[entity.id] = value }
            brightness = 0
        }
        entities[index] = entity.demoChanged(state: state, brightness: brightness)
        return result(nil)
    }
}

private extension RemoteHomeAssistantEntity {
    static func demo(
        _ id: String, _ name: String, state: String, area: String, device: String? = nil, symbol: String,
        control: Control, unit: String? = nil, brightness: Int? = nil
    ) -> Self {
        .init(
            id: id, name: name, state: state, unit: unit, section: area, device: device, symbol: symbol,
            control: control, brightness: brightness, isSelected: true,
            canOperate: control != .readOnly && state != "unavailable"
        )
    }

    func demoChanged(state: String, brightness: Int?) -> Self {
        let isLight = control == .dimmableLight
        return .init(
            id: id, name: name, state: state, unit: unit, deviceClass: deviceClass, section: section, device: device,
            symbol: isLight ? (state == "on" ? "lightbulb.fill" : "lightbulb") : symbol,
            control: control, brightness: brightness, isSelected: isSelected, canOperate: canOperate
        )
    }
}

extension RemoteReviewDemoRuntime {
    /// Publishes a snapshot at once, and after every command that changed something.
    func setHomeAssistantSubscription(_ subscription: RemoteHomeAssistantSubscription) {
        homeAssistant.subscription = subscription.scope.isEmpty ? nil : subscription
        publishHomeAssistant()
    }

    /// Publishes the result, then the changed home.
    func sendHomeAssistant(_ command: RemoteHomeAssistantCommand) {
        guard let macID = authenticatedMacID else { return }
        let before = homeAssistant.entities
        publish(.homeAssistantResult(macID, homeAssistant.perform(command)))
        if homeAssistant.entities != before { publishHomeAssistant() }
    }

    private func publishHomeAssistant() {
        guard let macID = authenticatedMacID, let subscription = homeAssistant.subscription,
              let snapshot = homeAssistant.snapshot(for: subscription) else { return }
        publish(.homeAssistant(macID, snapshot))
    }
}
