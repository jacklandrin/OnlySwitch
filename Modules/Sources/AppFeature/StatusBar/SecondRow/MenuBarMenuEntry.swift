import AppKit

/// Raw values of one element of a menu that isn't open, as read by the AX reader.
/// Menu text stays in memory and is never logged.
struct MenuBarMenuNode: Equatable, Sendable {
    enum Role: Equatable, Sendable {
        case menu, item, group, text, image, button, checkbox, other

        init(accessibilityRole: String) {
            switch accessibilityRole {
            case "AXMenu": self = .menu
            case "AXMenuItem": self = .item
            case "AXGroup": self = .group
            case "AXStaticText": self = .text
            case "AXImage": self = .image
            case "AXButton": self = .button
            case "AXCheckBox": self = .checkbox
            default: self = .other
            }
        }
    }

    /// Refers to the element in the reader's cache.
    let id: Int
    var role: Role
    var title = ""
    var enabled = true
    var hasActions = false
    var mark: String?
    var value: Int?
    var keyCharacter: String?
    var keyModifiers: Int?
    /// Nil when they couldn't be read.
    var children: [Self]? = []
}

/// One row of the rebuilt menu.
struct MenuBarMenuEntry: Equatable, Sendable, Identifiable {
    enum Kind: Equatable, Sendable { case separator, label, item, submenu }
    enum Mark: Equatable, Sendable { case none, on, mixed }

    struct Key: Equatable, Sendable {
        let character: String
        let modifiers: NSEvent.ModifierFlags
    }

    let id: Int
    var kind: Kind
    var title = ""
    var enabled = true
    var mark = Mark.none
    var key: Key?
    var children: [Self] = []

    static let maximumDepth = 5, maximumCount = 500

    /// Nil when any part of the menu can't be represented exactly.
    static func entries(of menu: MenuBarMenuNode) -> [Self]? {
        var count = 0
        guard let entries = entries(of: menu, depth: 1, count: &count), !entries.isEmpty else { return nil }
        return entries
    }

    func accepts(title: String?, enabled: Bool?) -> Bool {
        kind == .item && self.enabled && enabled == true && title == self.title
    }

    private static func entries(of menu: MenuBarMenuNode, depth: Int, count: inout Int) -> [Self]? {
        guard menu.role == .menu, depth <= maximumDepth, let children = menu.children else { return nil }
        var result = [Self]()
        for node in children {
            guard let entries = entries(for: node, depth: depth, count: &count) else { return nil }
            count += entries.count
            guard count <= maximumCount else { return nil }
            result += entries
        }
        return result
    }

    private static func entries(for node: MenuBarMenuNode, depth: Int, count: inout Int) -> [Self]? {
        guard node.role == .item, let children = node.children else { return nil }
        if children.isEmpty {
            // Without actions it is a custom view that says nothing about itself.
            guard node.hasActions else { return nil }
            if node.title.isEmpty {
                return node.enabled ? nil : [Self(id: node.id, kind: .separator, enabled: false)]
            }
            return [Self(
                id: node.id, kind: .item, title: node.title, enabled: node.enabled,
                mark: mark(node.mark), key: key(node)
            )]
        }
        let menus = children.filter { $0.role == .menu }
        var texts = [String]()
        var controls = [MenuBarMenuNode]()
        guard menus.count <= 1,
              collect(children.filter { $0.role != .menu }, texts: &texts, controls: &controls) else { return nil }
        if let menu = menus.first {
            // Controls beside a submenu would be lost.
            let text = texts.joined(separator: " ")
            let title = text.isEmpty ? node.title : text
            guard controls.isEmpty, !title.isEmpty,
                  let nested = entries(of: menu, depth: depth + 1, count: &count),
                  !nested.isEmpty || !node.enabled else { return nil }
            return [Self(
                id: node.id, kind: .submenu, title: title, enabled: node.enabled,
                mark: mark(node.mark), children: nested
            )]
        }
        // The row's own title may be an Interface Builder placeholder.
        let names = Set(controls.map(\.title))
        let text = texts.filter { !names.contains($0) }.joined(separator: " ")
        var result = text.isEmpty ? [] : [Self(id: node.id, kind: .label, title: text, enabled: false)]
        result += controls.map { control in
            var state = Mark.none
            if control.role == .checkbox {
                state = control.value == 1 ? .on : control.value == 2 ? .mixed : .none
            }
            return Self(id: control.id, kind: .item, title: control.title, enabled: control.enabled, mark: state)
        }
        return result.isEmpty ? nil : result
    }

    /// False for content with no safe menu equivalent.
    private static func collect(
        _ nodes: [MenuBarMenuNode], texts: inout [String], controls: inout [MenuBarMenuNode]
    ) -> Bool {
        for node in nodes {
            switch node.role {
            case .group:
                guard let children = node.children,
                      collect(children, texts: &texts, controls: &controls) else { return false }
            case .text:
                if !node.title.isEmpty { texts.append(node.title) }
            case .image:
                continue
            case .button, .checkbox:
                guard !node.title.isEmpty else { return false }
                controls.append(node)
            case .menu, .item, .other:
                return false
            }
        }
        return true
    }

    private static func mark(_ character: String?) -> Mark {
        guard let character, !character.isEmpty else { return .none }
        return ["-", "‐", "‑", "‒", "–", "—", "−"].contains(character) ? .mixed : .on
    }

    /// Carbon modifier bits. An uppercase key equivalent would add Shift by itself.
    private static func key(_ node: MenuBarMenuNode) -> Key? {
        guard let character = node.keyCharacter, !character.isEmpty else { return nil }
        let bits = node.keyModifiers ?? 0
        var modifiers: NSEvent.ModifierFlags = bits & 8 == 0 ? .command : []
        if bits & 1 != 0 { modifiers.insert(.shift) }
        if bits & 2 != 0 { modifiers.insert(.option) }
        if bits & 4 != 0 { modifiers.insert(.control) }
        return Key(character: character.lowercased(), modifiers: modifiers)
    }
}

struct MenuBarMenuSnapshot: Equatable, Sendable {
    let id: UUID
    let entries: [MenuBarMenuEntry]

    func entry(_ id: Int) -> MenuBarMenuEntry? {
        var pending = entries
        while let entry = pending.popLast() {
            if entry.id == id { return entry }
            pending += entry.children
        }
        return nil
    }
}
