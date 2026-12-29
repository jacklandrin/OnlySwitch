import AppKit
import ApplicationServices

/// Reading a closed menu and forwarding a choice to it. Nothing here is logged or persisted.
extension MenuBarRowAXReader {
    struct MenuCache {
        let id: UUID
        let item: MenuBarRowItem
        /// Indexed by node id.
        let elements: [AXUIElement]
    }

    /// Nil when the menu is open, unreadable in time or can't be represented.
    func menu(of item: MenuBarRowItem) -> MenuBarMenuSnapshot? {
        menuCache = nil
        deadline = .now + .milliseconds(500)
        guard item.canRebuildMenu, available(item), let element = unique(item)?.element,
              let status = values(element, [kAXChildrenAttribute, kAXExpandedAttribute, kAXSelectedAttribute]),
              (status[kAXExpandedAttribute] as? Bool ?? status[kAXSelectedAttribute] as? Bool) != true,
              let children = status[kAXChildrenAttribute] as? [AXUIElement] else { return nil }
        var root: AXUIElement?
        for child in children {
            guard let attributes = values(child, [kAXRoleAttribute]) else { return nil }
            if attributes[kAXRoleAttribute] as? String == kAXMenuRole as String {
                root = child
                break
            }
        }
        var elements = [AXUIElement]()
        var items = 0
        guard let root, let node = node(root, depth: 0, menus: 0, items: &items, elements: &elements),
              let entries = MenuBarMenuEntry.entries(of: node) else { return nil }
        let id = UUID()
        menuCache = MenuCache(id: id, item: item, elements: elements)
        return MenuBarMenuSnapshot(id: id, entries: entries)
    }

    /// Each snapshot is pressed at most once, and the status item never.
    func pick(_ item: MenuBarRowItem, snapshot: MenuBarMenuSnapshot, entry id: Int) -> Bool {
        let cache = menuCache
        menuCache = nil
        deadline = .now + .milliseconds(500)
        guard let cache, cache.id == snapshot.id, cache.item == item, let entry = snapshot.entry(id),
              cache.elements.indices.contains(id), available(item) else { return false }
        let element = cache.elements[id]
        guard let attributes = values(element, Self.nodeAttributes) else { return false }
        let node = Self.node(id: id, attributes: attributes)
        guard entry.accepts(title: node.title, enabled: node.enabled), prepare(element) else { return false }
        let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
        return MenuBarRowAX.MenuLifecycle.shouldObserve(after: result)
    }

    private static let nodeAttributes = [
        kAXRoleAttribute, kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute, kAXEnabledAttribute,
        kAXMenuItemMarkCharAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute
    ]

    private static func node(id: Int, attributes: [String: Any]) -> MenuBarMenuNode {
        func string(_ name: String) -> String? { attributes[name] as? String }
        func number(_ name: String) -> Int? { (attributes[name] as? NSNumber)?.intValue }
        let role = MenuBarMenuNode.Role(accessibilityRole: string(kAXRoleAttribute) ?? "")
        let title: String?
        switch role {
        case .text: title = string(kAXValueAttribute)
        case .button, .checkbox:
            let name = string(kAXTitleAttribute) ?? ""
            title = name.isEmpty ? string(kAXDescriptionAttribute) : name
        default: title = string(kAXTitleAttribute)
        }
        return MenuBarMenuNode(
            id: id, role: role, title: title ?? "",
            enabled: attributes[kAXEnabledAttribute] as? Bool ?? true,
            mark: string(kAXMenuItemMarkCharAttribute),
            value: role == .checkbox ? number(kAXValueAttribute) : nil,
            keyCharacter: string(kAXMenuItemCmdCharAttribute),
            keyModifiers: number(kAXMenuItemCmdModifiersAttribute)
        )
    }

    /// Nil when the tree is incomplete or over the limits. Reading a menu's children
    /// makes the app update it, without showing anything.
    private func node(
        _ element: AXUIElement, depth: Int, menus: Int, items: inout Int, elements: inout [AXUIElement]
    ) -> MenuBarMenuNode? {
        // Groups don't count as menu levels, so the tree itself is bounded too.
        guard depth < 32, elements.count < 4 * MenuBarMenuEntry.maximumCount,
              let attributes = values(element, Self.nodeAttributes) else { return nil }
        var node = Self.node(id: elements.count, attributes: attributes)
        elements.append(element)
        if node.role == .item {
            items += 1
            guard items <= MenuBarMenuEntry.maximumCount, let actions = actions(element) else { return nil }
            node.hasActions = !actions.isEmpty
        }
        guard [.menu, .item, .group].contains(node.role) else { return node }
        let menus = menus + (node.role == .menu ? 1 : 0)
        guard menus <= MenuBarMenuEntry.maximumDepth,
              let attributes = values(element, [kAXChildrenAttribute]) else { return nil }
        var children = [MenuBarMenuNode]()
        for child in attributes[kAXChildrenAttribute] as? [AXUIElement] ?? [] {
            guard let child = self.node(child, depth: depth + 1, menus: menus, items: &items, elements: &elements)
            else { return nil }
            children.append(child)
        }
        node.children = children
        return node
    }

    /// Each call may use what is left of the deadline, as an app can take long to fill a menu.
    private func prepare(_ element: AXUIElement) -> Bool {
        let left = (deadline - .now) / .seconds(1)
        return left > 0 && !Task.isCancelled && AXUIElementSetMessagingTimeout(element, Float(left)) == .success
    }

    /// Missing and unsupported attributes are left out; any other error fails the whole read.
    private func values(_ element: AXUIElement, _ names: [String]) -> [String: Any]? {
        var copied: CFArray?
        guard prepare(element),
              AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &copied) == .success,
              let values = copied as? [AnyObject], values.count == names.count else { return nil }
        var result = [String: Any]()
        for (name, value) in zip(names, values) {
            if CFGetTypeID(value) == AXValueGetTypeID() {
                let wrapped = value as! AXValue
                if AXValueGetType(wrapped) == .axError {
                    var error = AXError.success
                    guard AXValueGetValue(wrapped, .axError, &error),
                          error == .noValue || error == .attributeUnsupported else { return nil }
                    continue
                }
            }
            if !(value is NSNull) { result[name] = value }
        }
        return result
    }

    private func actions(_ element: AXUIElement) -> [String]? {
        var names: CFArray?
        guard prepare(element), AXUIElementCopyActionNames(element, &names) == .success else { return nil }
        return names as? [String]
    }
}
