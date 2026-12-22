import CoreGraphics
import Foundation

enum MenuBarExpansionStyle: String, Sendable {
    case inline, secondRow

    static func resolve(_ raw: String?, major: Int) -> Self {
        guard major >= 15, let raw else { return .inline }
        return Self(rawValue: raw) ?? .inline
    }

    /// Only a collapsed second row replaces the original divider image.
    func dividerSymbol(collapsed: Bool, panelVisible: Bool) -> String? {
        guard self == .secondRow, collapsed else { return nil }
        return panelVisible ? "chevron.up" : "chevron.down"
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
}

@MainActor
final class MenuBarInteractionSession {
    private(set) var current: UUID?
    private(set) var isActivating = false

    func begin() -> UUID {
        let id = UUID()
        isActivating = false
        current = id
        return id
    }

    func accepts(_ id: UUID) -> Bool { current == id }
    func startActivation(_ id: UUID) -> Bool {
        guard accepts(id), !isActivating else { return false }
        isActivating = true
        return true
    }

    func invalidate() {
        current = nil
        isActivating = false
    }
}
