import Foundation

/// The state of one entity without registry data.
struct HomeAssistantEntityState: Equatable, Sendable {
    var state: HomeAssistantStateValue
    var attributes: HomeAssistantAttributes
}

/// One compressed state event, already reduced to the attributes that are kept.
/// Its content is up to the implementation; only `HomeAssistantMessage.parse` creates it.
struct HomeAssistantStateEvent: Equatable, Sendable {
    /// `a`: complete states.
    let added: [HomeAssistantEntityID: HomeAssistantEntityState]
    /// `c`: differences to known states.
    let changed: [HomeAssistantEntityID: HomeAssistantStateDelta]
    /// `r`.
    let removed: [HomeAssistantEntityID]
    /// Entities of this event that could not be decoded.
    let skippedCount: Int

    init(_ event: [String: Any]) {
        var added: [HomeAssistantEntityID: HomeAssistantEntityState] = [:]
        var changed: [HomeAssistantEntityID: HomeAssistantStateDelta] = [:]
        var skippedCount = 0

        for (key, value) in event["a"] as? [String: Any] ?? [:] {
            guard let id = HomeAssistantEntityID(key), let object = value as? [String: Any],
                  let state = object["s"] as? String
            else {
                skippedCount += 1
                continue
            }
            var attributes = HomeAssistantAttributes()
            HomeAssistantAttributesPatch(object["a"]).apply(to: &attributes)
            added[id] = HomeAssistantEntityState(state: HomeAssistantStateValue(rawValue: state), attributes: attributes)
        }
        for (key, value) in event["c"] as? [String: Any] ?? [:] {
            guard let id = HomeAssistantEntityID(key), let object = value as? [String: Any] else {
                skippedCount += 1
                continue
            }
            let plus = object["+"] as? [String: Any] ?? [:]
            var patch = HomeAssistantAttributesPatch(plus["a"])
            patch.remove((object["-"] as? [String: Any])?["a"] as? [String] ?? [])
            changed[id] = HomeAssistantStateDelta(
                state: (plus["s"] as? String).map { HomeAssistantStateValue(rawValue: $0) },
                attributes: patch
            )
        }

        self.added = added
        self.changed = changed
        self.removed = (event["r"] as? [Any] ?? []).compactMap { ($0 as? String).flatMap { HomeAssistantEntityID($0) } }
        self.skippedCount = skippedCount
    }
}

struct HomeAssistantStateDelta: Equatable, Sendable {
    let state: HomeAssistantStateValue?
    let attributes: HomeAssistantAttributesPatch
}

/// The kept attributes that a message sets or removes. A value of an unexpected type removes.
struct HomeAssistantAttributesPatch: Equatable, Sendable {
    private enum Key: String, CaseIterable {
        case friendlyName = "friendly_name"
        case deviceClass = "device_class"
        case unit = "unit_of_measurement"
        case icon
        case brightness
        case supportedColorModes = "supported_color_modes"
    }

    private var touched: Set<Key> = []
    private var values = HomeAssistantAttributes()

    init(_ object: Any?) {
        guard let object = object as? [String: Any] else { return }
        touched = Set(Key.allCases.filter { object[$0.rawValue] != nil })
        values.friendlyName = Self.text(object[Key.friendlyName.rawValue])
        values.deviceClass = Self.text(object[Key.deviceClass.rawValue])
        values.unit = Self.text(object[Key.unit.rawValue])
        values.icon = Self.text(object[Key.icon.rawValue])
        values.brightness = (object[Key.brightness.rawValue] as? Int).flatMap { (0...255).contains($0) ? $0 : nil }
        let modes = object[Key.supportedColorModes.rawValue] as? [String] ?? []
        values.supportedColorModes = modes.prefix(16).map(\.homeAssistantSanitized)
    }

    mutating func remove(_ names: [String]) {
        for key in names.compactMap(Key.init(rawValue:)) {
            touched.insert(key)
            switch key {
            case .friendlyName: values.friendlyName = nil
            case .deviceClass: values.deviceClass = nil
            case .unit: values.unit = nil
            case .icon: values.icon = nil
            case .brightness: values.brightness = nil
            case .supportedColorModes: values.supportedColorModes = []
            }
        }
    }

    func apply(to attributes: inout HomeAssistantAttributes) {
        for key in touched {
            switch key {
            case .friendlyName: attributes.friendlyName = values.friendlyName
            case .deviceClass: attributes.deviceClass = values.deviceClass
            case .unit: attributes.unit = values.unit
            case .icon: attributes.icon = values.icon
            case .brightness: attributes.brightness = values.brightness
            case .supportedColorModes: attributes.supportedColorModes = values.supportedColorModes
            }
        }
    }

    private static func text(_ value: Any?) -> String? {
        (value as? String)?.homeAssistantSanitized
    }
}

struct HomeAssistantStateChange: Equatable, Sendable {
    /// Added or changed.
    var updated: Set<HomeAssistantEntityID> = []
    var removed: Set<HomeAssistantEntityID> = []
}

/// Applies `a`, `c` and `r` events to the known states.
struct HomeAssistantStateMerge: Equatable, Sendable {
    private(set) var states: [HomeAssistantEntityID: HomeAssistantEntityState] = [:]
    /// Entities that could not be decoded.
    private(set) var skippedCount = 0

    mutating func apply(_ event: HomeAssistantStateEvent) -> HomeAssistantStateChange {
        var change = HomeAssistantStateChange()
        skippedCount += event.skippedCount
        for (id, state) in event.added {
            states[id] = state
            change.updated.insert(id)
        }
        for (id, delta) in event.changed {
            guard var state = states[id] else { continue }
            if let value = delta.state { state.state = value }
            delta.attributes.apply(to: &state.attributes)
            states[id] = state
            change.updated.insert(id)
        }
        for id in event.removed where states.removeValue(forKey: id) != nil {
            change.updated.remove(id)
            change.removed.insert(id)
        }
        return change
    }
}
