import ApplicationServices

extension ScreenGuideAXWalker {
    /// Whether the element lies directly in a list or grid, as a photo does. A picture or cell in the row of a table does not:
    /// it may be a button of that row. Nil when the app does not answer.
    func isItem(_ node: Backend.Node) -> Bool? {
        switch backend.read([kAXParentAttribute], of: node) {
        case .unanswered: return nil
        case let .values(values):
            guard case let .node(parent) = values[kAXParentAttribute] else { return false }
            switch backend.read([kAXRoleAttribute], of: parent) {
            case .unanswered: return nil
            case let .values(values):
                guard case let .text(role) = values[kAXRoleAttribute] else { return false }
                return [kAXListRole, kAXGridRole, "AXCollection"].contains(role)
            case .gone, .refused: return false
            }
        case .gone, .refused: return false
        }
    }

    /// What shows only after a control was pressed.
    static var opened: Set<String> { [kAXMenuRole, kAXPopoverRole] }

    /// Whether it is in the toolbar of a native window, not in one that a web page calls so. That has to be seen up to the window.
    /// Nil when the app does not answer.
    func isInToolbar(_ node: Backend.Node) -> Bool? {
        guard let chain = chain(from: node) else { return nil }
        let roles = chain.around.map(\.role)
        return chain.isComplete && roles.contains(kAXToolbarRole) && !roles.contains("AXWebArea")
    }

    /// The controls whose menus or popovers are around it, outermost first. Nil when the app does not answer.
    func openers(around node: Backend.Node) -> [Backend.Node]? {
        guard let around = chain(from: node)?.around else { return nil }
        return zip(around, around.dropFirst()).filter { Self.opened.contains($0.0.role) }.map(\.1.node).reversed()
    }

    /// What the control that opened a menu or popover is called. Empty when that is unknown, also because the menu belongs to
    /// something that is no such control, for example to the window.
    func openerName(of node: Backend.Node) throws(Unanswered) -> String {
        guard let actions = backend.actions(of: node) else { throw Unanswered() }
        guard actions.contains(kAXPressAction) else { return "" }
        let own = try name(of: node)
        guard own.isEmpty else { return own }
        switch backend.read([kAXTitleUIElementAttribute], of: node) {
        case .unanswered: throw Unanswered()
        case .gone, .refused: return ""
        case let .values(values):
            guard case let .node(label) = values[kAXTitleUIElementAttribute] else { return "" }
            return try name(of: label)
        }
    }

    /// The element and what is around it, up to the window. Nil when the app does not answer.
    func around(_ node: Backend.Node) -> [(node: Backend.Node, role: String)]? { chain(from: node)?.around }

    /// The element and what is around it. Complete only if it goes up to the window.
    private func chain(from node: Backend.Node) -> (around: [(node: Backend.Node, role: String)], isComplete: Bool)? {
        var around: [(node: Backend.Node, role: String)] = []
        var current = node
        for _ in 0..<64 {
            switch backend.read([kAXRoleAttribute, kAXParentAttribute], of: current) {
            case .unanswered: return nil
            case .gone, .refused: return (around, false)
            case let .values(values):
                guard case let .text(role) = values[kAXRoleAttribute] else { return (around, false) }
                around.append((current, role))
                if [kAXWindowRole, kAXSheetRole, kAXApplicationRole].contains(role) { return (around, true) }
                guard case let .node(parent) = values[kAXParentAttribute] else { return (around, false) }
                current = parent
            }
        }
        return (around, false)
    }

    /// Whether a drag from there would move a file, a message or the like. Nil when the app does not answer.
    func isInCollection(_ node: Backend.Node) -> Bool? {
        var current = node
        for _ in 0..<16 {
            guard case let .values(values) = backend.read([kAXRoleAttribute, kAXParentAttribute], of: current),
                  case let .text(role) = values[kAXRoleAttribute] else { return nil }
            if Self.collections.contains(role) { return true }
            guard ![kAXWindowRole, kAXSheetRole, kAXApplicationRole].contains(role),
                  case let .node(parent) = values[kAXParentAttribute] else { return false }
            current = parent
        }
        return false
    }

    private static var collections: Set<String> {
        [kAXRowRole, kAXCellRole, kAXColumnRole, kAXTableRole, kAXOutlineRole, kAXListRole, kAXBrowserRole, kAXGridRole, "AXCollection"]
    }
}
