import Foundation

public struct HomeAssistantDevice: Equatable, Identifiable, Sendable {
    public let id: String
    /// The name given by the user, otherwise the device's own.
    public var name: String?
    public var areaID: String?

    public init(id: String, name: String?, areaID: String? = nil) {
        self.id = id
        self.name = name
        self.areaID = areaID
    }
}

public struct HomeAssistantArea: Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// One entry of `config/entity_registry/list_for_display`.
public struct HomeAssistantRegistryEntry: Equatable, Sendable {
    public var name: String?
    public var areaID: String?
    public var deviceID: String?
    /// Hidden in Home Assistant, or of the category config or diagnostic.
    public var isHiddenByDefault: Bool

    public init(name: String? = nil, areaID: String? = nil, deviceID: String? = nil, isHiddenByDefault: Bool = false) {
        self.name = name
        self.areaID = areaID
        self.deviceID = deviceID
        self.isHiddenByDefault = isHiddenByDefault
    }
}

/// Names and places. Every part may be empty: a list that could not be read only loses grouping.
public struct HomeAssistantRegistry: Equatable, Sendable {
    public var entries: [HomeAssistantEntityID: HomeAssistantRegistryEntry]
    public var devices: [String: HomeAssistantDevice]
    public var areas: [String: HomeAssistantArea]

    public init(
        entries: [HomeAssistantEntityID: HomeAssistantRegistryEntry] = [:],
        devices: [String: HomeAssistantDevice] = [:],
        areas: [String: HomeAssistantArea] = [:]
    ) {
        self.entries = entries
        self.devices = devices
        self.areas = areas
    }

    /// Joins a state with its registry entry. The name is the friendly name, then the registry name,
    /// then the readable id; control characters are removed and it has at most 255 characters.
    func entity(_ id: HomeAssistantEntityID, state: HomeAssistantEntityState) -> HomeAssistantEntity {
        let entry = entries[id]
        let name = [state.attributes.friendlyName, entry?.name]
            .compactMap { $0?.homeAssistantSanitized }
            .first { !$0.isEmpty }
        return HomeAssistantEntity(
            id: id,
            name: name ?? id.readableName,
            state: state.state,
            attributes: state.attributes,
            areaID: entry?.areaID,
            deviceID: entry?.deviceID,
            isHiddenByDefault: entry?.isHiddenByDefault ?? false
        )
    }

    // The payloads are the `result` values of the three list commands. `nil` means the payload as a
    // whole is unusable; a single bad item is skipped.

    static func parseEntries(_ payload: Data) -> [HomeAssistantEntityID: HomeAssistantRegistryEntry]? {
        guard let object = HomeAssistantJSON.object(payload) as? [String: Any],
              let list = object["entities"] as? [Any]
        else { return nil }
        let categories = object["entity_categories"] as? [String: Any] ?? [:]
        var entries: [HomeAssistantEntityID: HomeAssistantRegistryEntry] = [:]
        for case let item as [String: Any] in list {
            guard let id = (item["ei"] as? String).flatMap({ HomeAssistantEntityID($0) }) else { continue }
            let category = (item["ec"] as? Int).flatMap { categories[String($0)] as? String }
            entries[id] = HomeAssistantRegistryEntry(
                name: text(item["en"]),
                areaID: text(item["ai"]),
                deviceID: text(item["di"]),
                isHiddenByDefault: item["hb"] as? Bool == true || category == "config" || category == "diagnostic"
            )
        }
        return entries
    }

    static func parseDevices(_ payload: Data) -> [String: HomeAssistantDevice]? {
        guard let list = HomeAssistantJSON.object(payload) as? [Any] else { return nil }
        var devices: [String: HomeAssistantDevice] = [:]
        for case let item as [String: Any] in list {
            guard let id = text(item["id"]) else { continue }
            devices[id] = HomeAssistantDevice(
                id: id,
                name: text(item["name_by_user"]) ?? text(item["name"]),
                areaID: text(item["area_id"])
            )
        }
        return devices
    }

    static func parseAreas(_ payload: Data) -> [String: HomeAssistantArea]? {
        guard let list = HomeAssistantJSON.object(payload) as? [Any] else { return nil }
        var areas: [String: HomeAssistantArea] = [:]
        for case let item as [String: Any] in list {
            guard let id = text(item["area_id"]), let name = text(item["name"]) else { continue }
            areas[id] = HomeAssistantArea(id: id, name: name)
        }
        return areas
    }

    /// A sanitized, non-empty string.
    private static func text(_ value: Any?) -> String? {
        guard let text = (value as? String)?.homeAssistantSanitized, !text.isEmpty else { return nil }
        return text
    }
}
