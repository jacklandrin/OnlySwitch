import CoreGraphics
import Foundation

enum MenuBarExpansionStyle: String, Sendable {
    case inline, secondRow

    static func resolve(_ raw: String?, major: Int) -> Self {
        guard major >= 15, let raw else { return .inline }
        return Self(rawValue: raw) ?? .inline
    }

    /// Only a collapsed second row replaces the original divider image.
    func dividerSymbol(collapsed: Bool, panelVisible: Bool, revealing: Bool = false) -> String? {
        guard self == .secondRow else { return nil }
        if panelVisible, collapsed || revealing { return "chevron.up" }
        return collapsed ? "chevron.down" : nil
    }
}

struct MenuBarRowItem: Hashable, Sendable {
    let bundle: String
    let key: String
    let pid: Int32
    let name: String
    let display: UInt32
    var launched: Date?
    var captureFrame: CGRect? = nil
    var isOnlyExtra = false

    var isSystem: Bool { bundle == MenuBarSystemItem.agentBundle }

    /// The input menu lists only part of its items while closed, so a copy would be incomplete.
    var canRebuildMenu: Bool { !isSystem && bundle != MenuBarRowProcess.inputMenuBundle }
}

/// The second row's presentation and the click being handled end independently:
/// a click may outlive a closed row while the bar is temporarily revealed.
@MainActor
final class MenuBarInteractionSession {
    private(set) var current: UUID?
    private(set) var activation: UUID?

    var isActivating: Bool { activation != nil }

    func begin() -> UUID {
        let id = UUID()
        activation = nil
        current = id
        return id
    }

    func accepts(_ id: UUID) -> Bool { current == id }

    /// Each click replaces the earlier one.
    func startActivation(_ presentation: UUID) -> UUID? {
        guard accepts(presentation) else { return nil }
        let token = UUID()
        activation = token
        return token
    }

    func acceptsActivation(_ token: UUID) -> Bool { activation == token }

    func endActivation(_ token: UUID) {
        if acceptsActivation(token) { activation = nil }
    }

    func endPresentation() { current = nil }

    func invalidate() {
        current = nil
        activation = nil
    }
}
