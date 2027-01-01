import Foundation

public enum HomeAssistantAction: Equatable, Sendable {
    case turnOn, turnOff
    /// 0 to 100. 0 turns the light off.
    case setBrightness(percent: Int)
    case run, press
}

public enum HomeAssistantCommandError: Error, Equatable, Sendable {
    /// The domain is read-only, or the action does not fit the entity.
    case notSupported
    /// A value outside its range.
    case invalidValue
    /// The entity cannot be operated in its current state.
    case unavailable
    /// Nothing was sent: not connected, or the call belongs to an older generation.
    case notConnected
    /// Sent, but the connection was lost or no result came in time. Never sent again.
    case unconfirmed
    /// Home Assistant refused the call.
    case rejected(code: String)
}

/// The only way to get a service call. The initializer is private to this file.
public struct HomeAssistantServiceCall: Equatable, Sendable {
    public let domain: String
    public let service: String
    public let entityID: HomeAssistantEntityID
    /// Home Assistant's own scale, 1 to 255.
    public let brightness: Int?

    private init(domain: String, service: String, entityID: HomeAssistantEntityID, brightness: Int?) {
        self.domain = domain
        self.service = service
        self.entityID = entityID
        self.brightness = brightness
    }

    /// Throws `.notSupported`, `.invalidValue` or `.unavailable`.
    public static func make(
        _ action: HomeAssistantAction,
        for entity: HomeAssistantEntity
    ) throws(HomeAssistantCommandError) -> Self {
        let service: String
        var brightness: Int?
        switch (entity.control, action) {
        case (.toggle, .turnOn), (.light, .turnOn), (.run, .run):
            service = "turn_on"
        case (.toggle, .turnOff), (.light, .turnOff):
            service = "turn_off"
        case (.press, .press):
            service = "press"
        case let (.light(dimmable: true), .setBrightness(percent)):
            guard (0...100).contains(percent) else { throw .invalidValue }
            service = percent == 0 ? "turn_off" : "turn_on"
            brightness = percent == 0 ? nil : HomeAssistantBrightness.raw(fromPercent: percent)
        default:
            throw .notSupported
        }
        switch entity.state {
        case .unavailable:
            throw .unavailable
        case .unknown where entity.control != .run && entity.control != .press:
            // A scene or button that never ran is `unknown`.
            throw .unavailable
        default:
            break
        }
        return Self(domain: entity.id.domain, service: service, entityID: entity.id, brightness: brightness)
    }
}
