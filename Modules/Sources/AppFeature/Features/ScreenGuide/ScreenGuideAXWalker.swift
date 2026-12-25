import ApplicationServices
import ScreenGuide

/// Finds the controls of an app's front window and menus. Only reads. Used only inside an actor with its own queue.
struct ScreenGuideAXWalker<Backend: ScreenGuideAXReading> {
    typealias Node = Backend.Node
    typealias Values = [String: ScreenGuideAXValue<Node>]

    struct Root: Equatable {
        var window: Node
        /// The sheet that blocks the window, or the window itself.
        var container: Node
        /// What the window server calls the container.
        var screenWindow: ScreenGuideWindows.Window
        var isDialog: Bool

        static func == (left: Self, right: Self) -> Bool { left.window == right.window && left.container == right.container }
    }

    /// Enough to read a control again later.
    struct Entry {
        var node: Node
        /// Titled containers or menus, outermost first.
        var path: [Node] = []
        /// Texts of the dialog around it.
        var dialog: [Node] = []
        /// The controls whose menu or popover it is in, outermost first.
        var openers: [Node] = []
    }

    enum Facts {
        case found(ScreenGuideElementFacts, Values)
        case gone
        case unanswered
    }

    /// Silence says nothing, so it must not look like a missing window, name or action.
    struct Unanswered: Error {}

    let backend: Backend
    let pid: pid_t

    private static var attributes: [String] {
        [
            kAXRoleAttribute, kAXSubroleAttribute, kAXRoleDescriptionAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
            kAXPlaceholderValueAttribute, kAXIdentifierAttribute, kAXEnabledAttribute, kAXFocusedAttribute,
            kAXPositionAttribute, kAXSizeAttribute, kAXURLAttribute, kAXTitleUIElementAttribute, kAXChildrenAttribute,
        ]
    }
    static var maximumText: Int { 10_000 }
    static var maximumNodes: Int { 1500 }
    static var maximumChildren: Int { 200 }
    static var maximumControls: Int { 200 }
    static var maximumTexts: Int { 60 }
    static var maximumMenuItems: Int { 150 }
    /// Keeps a long history or bookmarks menu from crowding out the menus after it.
    static var maximumItemsPerMenu: Int { 40 }

    // MARK: Front window

    /// `windows` is ordered front to back. A sheet has its own entry there but is a child of its window here.
    func root(in windows: [ScreenGuideWindows.Window]) throws(Unanswered) -> Root? {
        var candidates: [(Node, CGRect?)] = []
        for window in try nodes(kAXWindowsAttribute, of: backend.application(pid)) { candidates.append((window, try frame(of: window))) }
        for screenWindow in windows {
            guard let window = candidates.first(where: { matches($0.1, screenWindow.frame) })?.0 else { continue }
            var root = Root(window: window, container: window, screenWindow: screenWindow, isDialog: try isDialog(window))
            // A sheet can have a sheet of its own.
            for _ in 0..<3 {
                var found: Node?
                for child in try nodes(kAXChildrenAttribute, of: root.container)
                where try text(kAXRoleAttribute, of: child) == kAXSheetRole { found = child; break }
                guard let sheet = found else { break }
                root.container = sheet
                root.isDialog = true
                let frame = try frame(of: sheet)
                root.screenWindow = windows.first { matches(frame, $0.frame) } ?? root.screenWindow
            }
            return root
        }
        return nil
    }

    private func isDialog(_ window: Node) throws(Unanswered) -> Bool {
        guard let values = try read([kAXSubroleAttribute, kAXModalAttribute], of: window) else { return false }
        if case .flag(true) = values[kAXModalAttribute] { return true }
        return [kAXDialogSubrole, kAXSystemDialogSubrole].contains(values.text(kAXSubroleAttribute))
    }

    private func matches(_ frame: CGRect?, _ other: CGRect) -> Bool {
        guard let frame else { return false }
        return abs(frame.minX - other.minX) <= 4 && abs(frame.minY - other.minY) <= 4
            && abs(frame.width - other.width) <= 4 && abs(frame.height - other.height) <= 4
    }

    // MARK: Controls

    /// Breadth first. Secure fields are left out together with everything inside them, and so are open menus when
    /// menus are not to be listed.
    func windowEntries(
        _ root: Root, includesMenus: Bool, until deadline: ContinuousClock.Instant
    ) -> (entries: [(Entry, ScreenGuideElementFacts)], isPartial: Bool, hasMoreTexts: Bool, hasWebArea: Bool) {
        var queue: [(entry: Entry, parent: Node?)] = [(Entry(node: root.container), nil)]
        var next = 0
        var controls: [(Entry, ScreenGuideElementFacts)] = [], texts = controls
        var isPartial = false
        var hasWebArea = false
        while next < queue.count {
            guard next < Self.maximumNodes, ContinuousClock.now < deadline, !Task.isCancelled else { isPartial = true; break }
            let (entry, parent) = queue[next]
            next += 1
            let answer = facts(of: entry, in: root)
            if case .unanswered = answer { isPartial = true }
            guard case let .found(facts, values) = answer, !facts.isSecure,
                  includesMenus || !Self.menuRoles.contains(facts.role) else { continue }
            if facts.role == "AXWebArea" { hasWebArea = true }
            if entry.node != root.container, !facts.frame.isEmpty, facts.pid == pid {
                if facts.role == kAXStaticTextRole, !facts.canPress {
                    texts.append((entry, facts))
                } else if isControl(facts) {
                    controls.append((entry, facts))
                }
            }
            let path = entry.node == root.container ? entry.path : path(in: entry, facts)
            guard case let .nodes(children) = values[kAXChildrenAttribute] else { continue }
            if children.count > Self.maximumChildren { isPartial = true }
            let openers = entry.openers + (Self.opened.contains(facts.role) ? [parent].compactMap(\.self) : [])
            queue += children.prefix(Self.maximumChildren).map { (Entry(node: $0, path: path, openers: openers), entry.node) }
        }
        let bounds = root.screenWindow.frame
        // What is on screen comes first when there is too much.
        let ordered = controls.filter { $0.1.frame.intersects(bounds) } + controls.filter { !$0.1.frame.intersects(bounds) }
        let shown = texts.filter { $0.1.frame.intersects(bounds) }
        // Some dialogs say what they are about only in their title.
        let title = root.isDialog && !((try? name(of: root.container)) ?? "").isEmpty ? [root.container] : []
        let dialog = root.isDialog ? title + shown.prefix(6).map(\.0.node) : []
        var result = Array(ordered.prefix(Self.maximumControls))
        if !dialog.isEmpty {
            // A text that is missing here makes the step out of date later, when it is read again.
            let spoken = dialog.map { (try? name(of: $0)) ?? "" }
            for index in result.indices {
                result[index].0.dialog = dialog
                result[index].1.dialogTexts = spoken
            }
        }
        let own = controls.count { !$0.1.subrole.hasSuffix("Button") }
        return (
            result + shown.prefix(Self.maximumTexts), isPartial || ordered.count > result.count || own == 0,
            shown.count > Self.maximumTexts, hasWebArea
        )
    }

    /// The titled containers around what is in this one.
    func path(in entry: Entry, _ facts: ScreenGuideElementFacts) -> [Node] {
        Array((entry.path + (Self.containers.contains(facts.role) && !facts.name.isEmpty ? [entry.node] : [])).suffix(3))
    }

    /// The first open popover of the window, or nil if there is none, it holds a text field or a button that applies or
    /// cancels, or not all of it can be read in time.
    func dismissablePopover(in root: Root, until deadline: ContinuousClock.Instant) -> Node? {
        guard let popover = first(from: root.container, until: deadline, where: { $0 == kAXPopoverRole }).found,
              case let .values(buttons) = backend.read([kAXDefaultButtonAttribute, kAXCancelButtonAttribute], of: popover) else { return nil }
        for button in buttons.values { if case .node = button { return nil } }
        let text = first(from: popover, until: deadline) { [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXWebArea"].contains($0) }
        return text.found == nil && text.isComplete ? popover : nil
    }

    private func first(from start: Node, until deadline: ContinuousClock.Instant, where matches: (String) -> Bool) -> (found: Node?, isComplete: Bool) {
        var queue = [start]
        var next = 0
        while next < queue.count {
            guard next < Self.maximumNodes, ContinuousClock.now < deadline, !Task.isCancelled,
                  case let .values(values) = backend.read([kAXRoleAttribute, kAXChildrenAttribute], of: queue[next]) else { return (nil, false) }
            if next > 0, let role = values.text(kAXRoleAttribute), matches(role) { return (queue[next], true) }
            next += 1
            if case let .nodes(children) = values[kAXChildrenAttribute] { queue += children }
        }
        return (nil, true)
    }

    /// Items of the closed menus. The Apple menu belongs to the system. Disabled items and submenus' titles are left out.
    func menuEntries(until deadline: ContinuousClock.Instant) -> [(Entry, ScreenGuideElementFacts)] {
        guard case let .values(values) = backend.read([kAXMenuBarAttribute], of: backend.application(pid)),
              case let .node(bar) = values[kAXMenuBarAttribute] else { return [] }
        var result: [(Entry, ScreenGuideElementFacts)] = []
        func add(_ item: Node, path: [Node], allowsSubmenu: Bool) {
            guard result.count < Self.maximumMenuItems, ContinuousClock.now < deadline, !Task.isCancelled else { return }
            let entry = Entry(node: item, path: path)
            guard case let .found(facts, values) = facts(of: entry, in: nil), facts.isEnabled, !facts.name.isEmpty,
                  facts.pid == pid else { return }
            guard case let .nodes(menus) = values[kAXChildrenAttribute], let menu = menus.first else {
                return result.append((entry, facts))
            }
            guard allowsSubmenu else { return }
            for child in children(of: menu) { add(child, path: path + [item], allowsSubmenu: false) }
        }
        for (index, title) in children(of: bar).dropFirst().enumerated() {
            for menu in children(of: title) {
                // The app's own menu holds Services, which start other apps.
                for item in children(of: menu).prefix(Self.maximumItemsPerMenu) { add(item, path: [title], allowsSubmenu: index > 0) }
            }
        }
        return result
    }

    /// The titles in the menu bar, with the Apple menu. The commands below them are not read.
    func menuBar() -> [(name: String, frame: CGRect?)] {
        guard case let .values(values) = backend.read([kAXMenuBarAttribute], of: backend.application(pid)),
              case let .node(bar) = values[kAXMenuBarAttribute] else { return [] }
        return children(of: bar).compactMap { item in
            guard let name = try? name(of: item), !name.isEmpty else { return nil }
            return (name, try? frame(of: item))
        }
    }

    private static var containers: Set<String> { ["AXGroup", "AXToolbar", "AXPopover", "AXTable", "AXOutline", "AXList", "AXTabGroup", "AXRow"] }

    private static var menuRoles: Set<String> { [kAXMenuRole, kAXMenuItemRole, kAXMenuBarRole, kAXMenuBarItemRole] }

    private func isControl(_ facts: ScreenGuideElementFacts) -> Bool {
        if facts.isText || !facts.actions.isDisjoint(with: ["AXScrollUpByPage", "AXScrollDownByPage"]) { return true }
        // Many web containers can be pressed and have no name. They only add noise.
        return facts.canPress && !(facts.name.isEmpty && ["AXGroup", "AXImage", "AXCell", "AXRow"].contains(facts.role))
    }

    // MARK: One control

    /// Reads everything again. A secure field's contents are never read.
    func facts(of entry: Entry, in root: Root?) -> Facts {
        do { return try completeFacts(of: entry, in: root) } catch { return .unanswered }
    }

    private func completeFacts(of entry: Entry, in root: Root?) throws(Unanswered) -> Facts {
        let values: Values
        switch backend.read(Self.attributes, of: entry.node) {
        case let .values(read): values = read
        case .gone: return .gone
        case .refused, .unanswered: return .unanswered
        }
        guard let owner = backend.pid(of: entry.node), let role = values.text(kAXRoleAttribute) else { return .unanswered }
        // A closed menu has no place on screen, but its title in the menu bar does. The menu of a control is open and has one.
        var place = values.frame()
        if role == kAXMenuItemRole, entry.openers.isEmpty { place = if let title = entry.path.first { try frame(of: title) } else { nil } }
        var facts = ScreenGuideElementFacts(pid: owner, role: role, frame: place ?? .zero)
        facts.subrole = values.text(kAXSubroleAttribute) ?? ""
        facts.roleDescription = values.text(kAXRoleDescriptionAttribute) ?? ""
        facts.placeholder = values.text(kAXPlaceholderValueAttribute) ?? ""
        facts.identifier = values.text(kAXIdentifierAttribute) ?? ""
        facts.labels = [values.text(kAXTitleAttribute), values.text(kAXDescriptionAttribute)].compactMap(\.self).filter { !$0.isEmpty }
        if case let .flag(isEnabled) = values[kAXEnabledAttribute] { facts.isEnabled = isEnabled }
        if case let .flag(isFocused) = values[kAXFocusedAttribute] { facts.isFocused = isFocused }
        if case let .url(link) = values[kAXURLAttribute] { facts.link = link }
        if facts.labels.isEmpty, case let .node(label) = values[kAXTitleUIElementAttribute] {
            facts.labels = [try name(of: label)].filter { !$0.isEmpty }
        }
        guard !facts.isSecure else { return .found(facts, values) }
        guard let actions = backend.actions(of: entry.node) else { throw Unanswered() }
        facts.actions = actions
        // Only asked where they matter, because they take a few more calls.
        if ScreenGuideSharing.looksLikeShareButton(facts) {
            guard let isInToolbar = isInToolbar(entry.node) else { throw Unanswered() }
            facts.isInToolbar = isInToolbar
        }
        if !facts.isEnabled, facts.canPress, ScreenGuideElementFacts.itemRoles.contains(role) {
            guard let isItem = isItem(entry.node) else { throw Unanswered() }
            facts.isInCollection = isItem
        }
        try readContents(of: entry.node, into: &facts)
        for node in entry.path { facts.path.append(try name(of: node)) }
        for node in entry.openers { facts.openers.append(try openerName(of: node)) }
        for node in entry.dialog { facts.dialogTexts.append(try name(of: node)) }
        if let root, role == kAXButtonRole, let buttons = try read(
            [kAXDefaultButtonAttribute, kAXCancelButtonAttribute], of: root.container
        ) {
            if case let .node(button) = buttons[kAXDefaultButtonAttribute] { facts.isDefaultButton = button == entry.node }
            if case let .node(button) = buttons[kAXCancelButtonAttribute] { facts.isCancelButton = button == entry.node }
        }
        return .found(facts, values)
    }

    private func readContents(of node: Node, into facts: inout ScreenGuideElementFacts) throws(Unanswered) {
        var length: Double?
        if facts.isText {
            facts.isValueSettable = backend.isSettable(kAXValueAttribute, of: node)
            facts.isFocusSettable = backend.isSettable(kAXFocusedAttribute, of: node)
            // A password that is being shown is no longer a secure field.
            if ScreenGuideActPolicy.namesPassword(facts) { facts.hasLongValue = true; return }
            guard case let .values(sizes) = backend.read(
                [kAXNumberOfCharactersAttribute, kAXSelectedTextRangeAttribute], of: node
            ) else { facts.hasLongValue = true; return }
            if case let .range(selection) = sizes[kAXSelectedTextRangeAttribute] { facts.selection = selection }
            // Asked first, because reading a whole book would block the app.
            if case let .number(count) = sizes[kAXNumberOfCharactersAttribute] { length = count }
            if let length, length > Double(Self.maximumText) { facts.hasLongValue = true; return }
        } else if ![kAXStaticTextRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXSliderRole,
                    kAXIncrementorRole, kAXDisclosureTriangleRole].contains(facts.role) { return }
        let contents: Values
        switch backend.read([kAXValueAttribute], of: node) {
        case let .values(read): contents = read
        case .unanswered where !facts.isText: throw Unanswered()
        default: facts.hasLongValue = facts.isText; return
        }
        let value: String? = switch contents[kAXValueAttribute] {
        case let .text(text): text
        case let .number(number): String(format: "%g", number)
        case let .flag(flag): flag ? "1" : "0"
        default: nil
        }
        if facts.role == kAXStaticTextRole {
            if let value, !value.isEmpty { facts.labels.append(String(value.prefix(500))) }
        } else if let value, value.count > Self.maximumText {
            facts.hasLongValue = true
        } else {
            facts.value = value
            // Something is there that cannot be read, so it must not pass for an empty field.
            if value == nil, let length, length > 0 { facts.hasLongValue = true }
        }
    }

    // MARK: Small reads

    private func read(_ attributes: [String], of node: Node) throws(Unanswered) -> Values? {
        switch backend.read(attributes, of: node) {
        case let .values(values): return values
        case .gone, .refused: return nil
        case .unanswered: throw Unanswered()
        }
    }

    func name(of node: Node) throws(Unanswered) -> String {
        guard let values = try read([kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute], of: node) else { return "" }
        if let name = [values.text(kAXTitleAttribute), values.text(kAXDescriptionAttribute)].compactMap(\.self).first(where: { !$0.isEmpty }) {
            return name
        }
        guard values.text(kAXRoleAttribute) == kAXStaticTextRole else { return "" }
        return String((try text(kAXValueAttribute, of: node) ?? "").prefix(500))
    }

    func title(of node: Node) -> String { (try? text(kAXTitleAttribute, of: node)) ?? "" }

    private func text(_ attribute: String, of node: Node) throws(Unanswered) -> String? {
        try read([attribute], of: node)?.text(attribute)
    }

    private func children(of node: Node) -> [Node] { (try? nodes(kAXChildrenAttribute, of: node)) ?? [] }

    private func nodes(_ attribute: String, of node: Node) throws(Unanswered) -> [Node] {
        guard let values = try read([attribute], of: node), case let .nodes(nodes) = values[attribute] else { return [] }
        return Array(nodes.prefix(Self.maximumChildren))
    }

    private func frame(of node: Node) throws(Unanswered) -> CGRect? {
        try read([kAXPositionAttribute, kAXSizeAttribute], of: node)?.frame()
    }
}

private extension Dictionary where Key == String {
    func text<Node>(_ attribute: String) -> String? where Value == ScreenGuideAXValue<Node> {
        if case let .text(text) = self[attribute] { text } else { nil }
    }
    func frame<Node>() -> CGRect? where Value == ScreenGuideAXValue<Node> {
        guard case let .point(origin) = self[kAXPositionAttribute], case let .size(size) = self[kAXSizeAttribute],
              [origin.x, origin.y, size.width, size.height].allSatisfy(\.isFinite), size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
