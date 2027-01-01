import Foundation

public enum HomeAssistantStateValue: Equatable, Sendable {
    case on, off, unavailable, unknown
    case other(String)

    public init(rawValue: String) {
        self = switch rawValue {
        case "on": .on
        case "off": .off
        case "unavailable": .unavailable
        case "unknown": .unknown
        default: .other(rawValue.homeAssistantSanitized)
        }
    }
}

/// The only attributes that are kept. Everything else is dropped while decoding.
public struct HomeAssistantAttributes: Equatable, Sendable {
    public var friendlyName: String?
    public var deviceClass: String?
    public var unit: String?
    public var icon: String?
    /// Home Assistant's own scale, 1 to 255. `nil` while a light is off.
    public var brightness: Int?
    public var supportedColorModes: [String]

    public init(
        friendlyName: String? = nil,
        deviceClass: String? = nil,
        unit: String? = nil,
        icon: String? = nil,
        brightness: Int? = nil,
        supportedColorModes: [String] = []
    ) {
        self.friendlyName = friendlyName
        self.deviceClass = deviceClass
        self.unit = unit
        self.icon = icon
        self.brightness = brightness
        self.supportedColorModes = supportedColorModes
    }
}

/// What an entity can do. Depends on the domain and the colour modes, not on the current state.
public enum HomeAssistantControl: Equatable, Sendable {
    case toggle
    case light(dimmable: Bool)
    case run
    case press
    case readOnly
}

public struct HomeAssistantEntity: Equatable, Identifiable, Sendable {
    public let id: HomeAssistantEntityID
    public var name: String
    public var state: HomeAssistantStateValue
    public var attributes: HomeAssistantAttributes
    /// The entity's own area. `HomeAssistantHome` falls back to the area of its device.
    public var areaID: String?
    public var deviceID: String?
    public var isHiddenByDefault: Bool

    public init(
        id: HomeAssistantEntityID,
        name: String,
        state: HomeAssistantStateValue,
        attributes: HomeAssistantAttributes = HomeAssistantAttributes(),
        areaID: String? = nil,
        deviceID: String? = nil,
        isHiddenByDefault: Bool = false
    ) {
        self.id = id
        self.name = name
        self.state = state
        self.attributes = attributes
        self.areaID = areaID
        self.deviceID = deviceID
        self.isHiddenByDefault = isHiddenByDefault
    }

    public var control: HomeAssistantControl {
        switch id.domain {
        case "light": .light(dimmable: attributes.supportedColorModes.contains { $0 != "onoff" && $0 != "unknown" })
        case "switch", "input_boolean", "fan": .toggle
        case "scene", "script": .run
        case "button": .press
        default: .readOnly
        }
    }
}
