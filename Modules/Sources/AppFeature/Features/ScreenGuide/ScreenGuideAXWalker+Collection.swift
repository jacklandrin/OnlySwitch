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
