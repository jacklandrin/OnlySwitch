import Foundation
import RemoteCore

/// A text that is either translated or comes from Home Assistant and is shown as it is.
enum RemoteHomeAssistantText: Equatable, Sendable {
    /// One of `RemoteHomeAssistantStrings.keys`.
    case key(String)
    case verbatim(String)

    var localized: String {
        switch self {
        case let .key(key): String(localized: String.LocalizationValue(key))
        case let .verbatim(text): text
        }
    }

    /// The state in words, a number in the language of the user with its unit, or a time as a date.
    /// Anything else is shown as Home Assistant sends it.
    static func state(
        _ state: String, unit: String?, deviceClass: String?, locale: Locale = .current, timeZone: TimeZone = .current
    ) -> Self {
        if let key = RemoteHomeAssistantStrings.key(forState: state) { return .key(key) }
        if deviceClass == "timestamp", let date = date(from: state) {
            var style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
            style.timeZone = timeZone
            return .verbatim(date.formatted(style))
        }
        guard let unit else { return .verbatim(state) }
        return .verbatim("\(number(state, locale: locale) ?? state) \(unit)")
    }

    private static func date(from state: String) -> Date? {
        (try? Date(state, strategy: .iso8601))
            ?? (try? Date(state, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }

    /// A plain decimal number, with as many decimals as Home Assistant sends.
    private static func number(_ state: String, locale: Locale) -> String? {
        guard state.wholeMatch(of: /-?[0-9]{1,15}(\.[0-9]{1,6})?/) != nil,
              let value = Decimal(string: state, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        let decimals = state.split(separator: ".").dropFirst().first?.count ?? 0
        return value.formatted(.number.precision(.fractionLength(decimals)).locale(locale))
    }
}

/// How a row or a module shows one entity. All decisions are here; the views only draw it.
struct RemoteHomeAssistantTile: Equatable, Sendable {
    enum Status: CaseIterable, Equatable, Sendable {
        case ready
        /// The Mac has not answered yet.
        case loading
        case macOffline, needsUpgrade
        case notConfigured, connecting, offline, needsAttention
        /// Connected, but Home Assistant does not have the entity.
        case missing
    }

    var status: Status
    var name: String
    var symbol: String
    /// `nil` for a scene, script or button, and in a module also whenever `noticeKey` replaces it.
    var state: RemoteHomeAssistantText?
    /// Why it cannot be used, or why the last command failed: one of `RemoteHomeAssistantStrings.keys`.
    var noticeKey: String?
    /// The reported state of a light, switch or fan, never the wish. `nil` for everything else.
    var isOn: Bool?
    /// On, and the value is a present one.
    var isActive: Bool
    /// Not connected, missing or unavailable.
    var isDimmed: Bool
    /// The same as `canOperate`.
    var isEnabled: Bool
    var isSending: Bool
    /// `nil` if a tap does nothing. Also set without Plus: the tap then asks for it.
    var tap: RemoteHomeAssistantCommand.Action?
    /// 0 to 100. `nil` if there is no slider.
    var percent: Int?
}

extension RemoteHomeAssistantFeature.State {
    /// A placed module. `fallbackTitle` is the name it was placed with.
    func tile(for entityID: String, fallbackTitle: String?) -> RemoteHomeAssistantTile {
        let entity = entity(entityID)
        let status = status(of: entityID, entity: entity)
        let isReady = status == .ready
        let notice = isReady
            ? failures[entityID].map { RemoteHomeAssistantStrings.key(for: $0) }
            : RemoteHomeAssistantStrings.key(for: status)
        var tile = makeTile(entityID, entity: entity, status: status)
        tile.name = entity?.name ?? fallbackTitle ?? RemoteHomeAssistantEntityID.readableName(of: entityID)
        tile.symbol = (isReady ? entity?.symbol : nil) ?? RemoteHomeAssistantEntityID.symbol(of: entityID)
        tile.noticeKey = notice
        // An old state is not shown as the present one.
        if notice != nil { tile.state = nil }
        if isReady == false { tile.percent = nil }
        return tile
    }

    /// A row of the tab. Unlike a module it keeps the last known state without a connection, because the
    /// tab says once above the list why it is dimmed.
    func row(for entity: RemoteHomeAssistantEntity) -> RemoteHomeAssistantTile {
        var tile = makeTile(entity.id, entity: entity, status: status(of: entity.id, entity: entity))
        tile.noticeKey = failures[entity.id].map { RemoteHomeAssistantStrings.key(for: $0) }
        return tile
    }

    private func status(of entityID: String, entity: RemoteHomeAssistantEntity?) -> RemoteHomeAssistantTile.Status {
        guard connectionState == .authenticated else { return .macOffline }
        if isUpgradeRequired { return .needsUpgrade }
        guard let snapshot else { return .loading }
        switch snapshot.status {
        case .notConfigured: return .notConfigured
        case .connecting: return .connecting
        case .offline: return .offline
        case .needsAttention: return .needsAttention
        case .connected:
            if entity != nil { return .ready }
            // Only an answer that was asked for the entity says that it is gone.
            return snapshotScope?.entityIDs.contains(entityID) == true ? .missing : .loading
        }
    }

    private func makeTile(
        _ entityID: String, entity: RemoteHomeAssistantEntity?, status: RemoteHomeAssistantTile.Status
    ) -> RemoteHomeAssistantTile {
        let isReady = status == .ready
        let isUnavailable = entity?.state == "unavailable"
        var state: RemoteHomeAssistantText?
        // The state of a scene, script or button is only the time of its last run.
        if let entity, (entity.control != .run && entity.control != .press) || isUnavailable {
            state = .state(entity.state, unit: entity.unit, deviceClass: entity.deviceClass)
        }
        let isSwitch = entity?.control == .toggle || entity?.control == .dimmableLight
        let isOn = isSwitch ? entity?.state == "on" : nil
        let isEnabled = entity.map(canOperate) ?? false
        let tap: RemoteHomeAssistantCommand.Action? = switch entity?.control {
        case .toggle, .dimmableLight: isOn == true ? .turnOff : .turnOn
        case .run: .run
        case .press: .press
        case .readOnly, nil: nil
        }
        return .init(
            status: status,
            name: entity?.name ?? "",
            symbol: entity?.symbol ?? "",
            state: state,
            noticeKey: nil,
            isOn: isOn,
            isActive: isReady && isOn == true,
            isDimmed: isReady == false || isUnavailable,
            isEnabled: isEnabled,
            isSending: pending.values.contains(entityID),
            tap: isEnabled ? tap : nil,
            percent: entity?.control == .dimmableLight ? drafts[entityID]?.percent ?? entity?.brightness ?? 0 : nil
        )
    }
}

/// What an entity id says by itself, for an entity the Mac did not send.
enum RemoteHomeAssistantEntityID {
    /// `light.desk_lamp` becomes "Desk Lamp".
    static func readableName(of entityID: String) -> String {
        let words = entityID.drop { $0 != "." }.dropFirst()
            .split(separator: "_")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return words.isEmpty ? entityID : words.joined(separator: " ")
    }

    /// The symbol of the domain, the same as on the Mac.
    static func symbol(of entityID: String) -> String {
        switch entityID.prefix(while: { $0 != "." }) {
        case "light": "lightbulb"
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
