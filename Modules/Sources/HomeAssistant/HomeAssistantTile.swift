import Foundation

/// How a module shows one entity, derived from the session. Without logic in the view.
public struct HomeAssistantTile: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        /// Connected, and Home Assistant has the entity.
        case connected
        /// On the way to a connection. Every opening of the window passes through it, so it is not called offline.
        case connecting
        case offline
        /// Connected, but Home Assistant does not have the entity.
        case missing
    }

    public enum Tap: Equatable, Sendable {
        case perform(HomeAssistantAction)
        /// A read-only entity opens the Home Assistant tab.
        case openTab
        case none
    }

    public var status: Status
    /// From `home`, otherwise the readable entity id.
    public var name: String
    public var symbolName: String
    /// The state in words. `nil` for a scene, script or button, and whenever `noticeKey` replaces it.
    public var stateText: String?
    /// The localization key of why it cannot be used, or of the last failed command.
    public var noticeKey: String?
    /// A connected light, switch or fan that is on.
    public var isActive: Bool
    /// Not connected, missing or unavailable.
    public var isDimmed: Bool
    /// The same as `canOperate`.
    public var isEnabled: Bool
    public var isSending: Bool
    public var tap: Tap
    /// 0 to 100. `nil` if there is no slider: for anything but a dimmable light.
    public var percent: Int?
}

extension HomeAssistantFeature.State {
    /// The symbol of an entity. Without a connection an old state is not shown as the present one.
    public func symbolName(of id: HomeAssistantEntityID) -> String {
        (phase == .connected ? home.entities[id]?.symbolName : nil) ?? id.symbolName
    }

    public func tile(for id: HomeAssistantEntityID) -> HomeAssistantTile {
        let entity = home.entities[id]
        let status: HomeAssistantTile.Status = switch phase {
        case .connected: entity == nil ? .missing : .connected
        case .connecting, .authenticating, .loading: .connecting
        default: .offline
        }
        let isConnected = status == .connected
        let noticeKey: String? = switch status {
        case .connected: errors[id].map { HomeAssistantStrings.key(for: $0) }
        case .connecting: "Connecting…"
        case .offline: "Home Assistant is offline"
        case .missing: "Not found in Home Assistant"
        }
        let control = entity?.control
        let canSwitch = control == .toggle || control == .light(dimmable: true) || control == .light(dimmable: false)
        return HomeAssistantTile(
            status: status,
            name: entity?.name ?? id.readableName,
            symbolName: symbolName(of: id),
            stateText: noticeKey == nil ? entity?.stateText : nil,
            noticeKey: noticeKey,
            isActive: isConnected && canSwitch && entity?.state == .on,
            isDimmed: !isConnected || entity?.state == .unavailable,
            isEnabled: canOperate(id),
            isSending: inFlight.contains(id),
            tap: tap(on: id),
            percent: control == .light(dimmable: true) ? brightnessPercent(of: id) : nil
        )
    }

    private func tap(on id: HomeAssistantEntityID) -> HomeAssistantTile.Tap {
        guard let entity = home.entities[id] else { return .none }
        // The tab also explains a missing connection.
        if entity.control == .readOnly { return .openTab }
        guard canOperate(id) else { return .none }
        return switch entity.control {
        case .toggle, .light: .perform(entity.state == .on ? .turnOff : .turnOn)
        case .run: .perform(.run)
        case .press: .perform(.press)
        case .readOnly: .openTab
        }
    }
}
