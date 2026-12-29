import AppKit
import Testing
@testable import AppFeature

struct MenuBarMenuEntryTests {
    private typealias Node = MenuBarMenuNode

    private func menu(_ children: [MenuBarMenuNode]?) -> MenuBarMenuNode {
        Node(id: 0, role: .menu, children: children)
    }

    private func item(_ id: Int, _ title: String = "Open", children: [MenuBarMenuNode]? = []) -> MenuBarMenuNode {
        Node(id: id, role: .item, title: title, hasActions: true, children: children)
    }

    /// A custom view has no actions of its own.
    private func row(_ children: [MenuBarMenuNode]) -> MenuBarMenuNode {
        Node(id: 1, role: .item, children: children)
    }

    private func text(_ id: Int, _ title: String) -> MenuBarMenuNode {
        Node(id: id, role: .text, title: title)
    }

    // MARK: Ordinary items

    @Test func buildsOrdinaryItemsInOrder() {
        var disabled = item(3, "Unavailable")
        disabled.enabled = false
        let separator = Node(id: 2, role: .item, enabled: false, hasActions: true)
        #expect(MenuBarMenuEntry.entries(of: menu([item(1), separator, disabled])) == [
            .init(id: 1, kind: .item, title: "Open"),
            .init(id: 2, kind: .separator, enabled: false),
            .init(id: 3, kind: .item, title: "Unavailable", enabled: false)
        ])
    }

    @Test("Duplicate titles, such as alternates, stay separate entries")
    func keepsAlternates() {
        #expect(MenuBarMenuEntry.entries(of: menu([item(1, "Quit"), item(2, "Quit")]))?.map(\.id) == [1, 2])
    }

    @Test(arguments: [
        (String?.none, MenuBarMenuEntry.Mark.none), ("", .none), ("✓", .on), ("•", .on), ("-", .mixed), ("–", .mixed)
    ])
    func readsMark(character: String?, expected: MenuBarMenuEntry.Mark) {
        var node = item(1)
        node.mark = character
        #expect(MenuBarMenuEntry.entries(of: menu([node]))?.first?.mark == expected)
    }

    struct KeyCase: Sendable {
        let modifiers: Int?
        let expected: NSEvent.ModifierFlags
    }

    /// An uppercase NSMenuItem key equivalent would add Shift by itself.
    @Test("Carbon modifiers become AppKit flags and letters become lowercase", arguments: [
        KeyCase(modifiers: nil, expected: .command),
        KeyCase(modifiers: 0, expected: .command),
        KeyCase(modifiers: 1, expected: [.command, .shift]),
        KeyCase(modifiers: 2, expected: [.command, .option]),
        KeyCase(modifiers: 4, expected: [.command, .control]),
        KeyCase(modifiers: 8, expected: []),
        KeyCase(modifiers: 15, expected: [.shift, .option, .control])
    ])
    func readsKeyEquivalent(value: KeyCase) {
        var node = item(1)
        node.keyCharacter = "Q"
        node.keyModifiers = value.modifiers
        let key = MenuBarMenuEntry.entries(of: menu([node]))?.first?.key
        #expect(key == .init(character: "q", modifiers: value.expected))
    }

    @Test(arguments: [String?.none, ""])
    func missingKeyCharacterHasNoKey(character: String?) throws {
        var node = item(1)
        node.keyCharacter = character
        let entry = try #require(MenuBarMenuEntry.entries(of: menu([node]))?.first)
        #expect(entry.key == nil)
    }

    // MARK: Submenus

    @Test func buildsNestedSubmenus() {
        let nested = item(1, "More", children: [Node(id: 2, role: .menu, children: [item(3)])])
        #expect(MenuBarMenuEntry.entries(of: menu([nested])) == [
            .init(id: 1, kind: .submenu, title: "More", children: [.init(id: 3, kind: .item, title: "Open")])
        ])
    }

    @Test("A custom row with a submenu takes its title from the visible text")
    func customRowWithSubmenu() {
        let custom = row([text(2, "Devices"), Node(id: 3, role: .menu, children: [item(4)])])
        #expect(MenuBarMenuEntry.entries(of: menu([custom])) == [
            .init(id: 1, kind: .submenu, title: "Devices", children: [.init(id: 4, kind: .item, title: "Open")])
        ])
    }

    @Test("Only a disabled submenu may be empty", arguments: [true, false])
    func emptySubmenu(enabled: Bool) {
        var parent = item(1, "Recent", children: [Node(id: 2, role: .menu)])
        parent.enabled = enabled
        let expected: [MenuBarMenuEntry]? = enabled
            ? nil : [.init(id: 1, kind: .submenu, title: "Recent", enabled: false)]
        #expect(MenuBarMenuEntry.entries(of: menu([parent])) == expected)
    }

    // MARK: Custom rows

    @Test func textRowBecomesLabel() {
        // Interface Builder leaves a placeholder title on items that have a view.
        var custom = row([
            Node(id: 2, role: .group, children: [text(3, "Connected"), Node(id: 4, role: .image)]), text(5, "12 ms")
        ])
        custom.title = "Item"
        #expect(MenuBarMenuEntry.entries(of: menu([custom])) == [
            .init(id: 1, kind: .label, title: "Connected 12 ms", enabled: false)
        ])
    }

    @Test("Controls become entries with their own identity, after the row's other text")
    func controlRowBecomesEntries() {
        var checkbox = Node(id: 4, role: .checkbox, title: "Notify", hasActions: true)
        checkbox.value = 1
        let button = Node(id: 5, role: .button, title: "Pause", enabled: false, hasActions: true)
        let custom = row([text(2, "Downloads"), text(3, "Notify"), checkbox, button])
        #expect(MenuBarMenuEntry.entries(of: menu([custom])) == [
            .init(id: 1, kind: .label, title: "Downloads", enabled: false),
            .init(id: 4, kind: .item, title: "Notify", mark: .on),
            .init(id: 5, kind: .item, title: "Pause", enabled: false)
        ])
    }

    @Test(arguments: [(Int?.none, MenuBarMenuEntry.Mark.none), (0, .none), (1, .on), (2, .mixed)])
    func readsCheckboxValue(value: Int?, expected: MenuBarMenuEntry.Mark) {
        var checkbox = Node(id: 2, role: .checkbox, title: "Notify", hasActions: true)
        checkbox.value = value
        #expect(MenuBarMenuEntry.entries(of: menu([row([checkbox])]))?.first?.mark == expected)
    }

    @Test("Roles without a safe menu equivalent are not guessed", arguments: [
        "AXSlider", "AXTextField", "AXTextArea", "AXWebArea", "AXPopUpButton", "AXRadioButton", "AXUnknown"
    ])
    func unsupportedRole(name: String) {
        #expect(Node.Role(accessibilityRole: name) == .other)
    }

    @Test(arguments: zip(
        ["AXMenu", "AXMenuItem", "AXGroup", "AXStaticText", "AXImage", "AXButton", "AXCheckBox"],
        [MenuBarMenuNode.Role.menu, .item, .group, .text, .image, .button, .checkbox]
    ))
    func supportedRole(name: String, expected: MenuBarMenuNode.Role) {
        #expect(Node.Role(accessibilityRole: name) == expected)
    }

    // MARK: Fallback

    static let unrepresentable: [(String, MenuBarMenuNode)] = [
        ("an unknown control", .init(id: 1, role: .item, children: [.init(id: 2, role: .other, title: "Volume")])),
        ("an unnamed button", .init(id: 1, role: .item, children: [.init(id: 2, role: .button, hasActions: true)])),
        ("only an image", .init(id: 1, role: .item, children: [.init(id: 2, role: .image)])),
        ("a view without accessibility", .init(id: 1, role: .item, title: "Item")),
        ("no title", .init(id: 1, role: .item, hasActions: true)),
        ("unreadable children", .init(id: 1, role: .item, title: "More", hasActions: true, children: nil)),
        ("an unreadable submenu", .init(id: 1, role: .item, title: "More", hasActions: true, children: [
            .init(id: 2, role: .menu, children: nil)
        ])),
        ("something other than an item", .init(id: 1, role: .button, title: "Open", hasActions: true))
    ]

    @Test("One row that can't be represented rejects the whole menu", arguments: unrepresentable)
    func rejectsWholeMenu(reason: String, node: MenuBarMenuNode) {
        #expect(MenuBarMenuEntry.entries(of: menu([item(100), node])) == nil, "A row with \(reason)")
    }

    @Test func rejectsEmptyAndUnreadableMenus() {
        #expect(MenuBarMenuEntry.entries(of: menu([])) == nil)
        #expect(MenuBarMenuEntry.entries(of: menu(nil)) == nil)
        #expect(MenuBarMenuEntry.entries(of: item(1)) == nil)
    }

    @Test("The menu itself is level 1", arguments: [(5, true), (6, false)])
    func limitsDepth(levels: Int, accepted: Bool) {
        var root = menu([item(1)])
        for level in 1..<levels {
            root = menu([item(level * 10, "More", children: [root])])
        }
        #expect((MenuBarMenuEntry.entries(of: root) != nil) == accepted)
    }

    @Test("Nested entries count towards the limit", arguments: [(498, true), (499, false)])
    func limitsCount(nested: Int, accepted: Bool) {
        let children = (0..<nested).map { item($0 + 10) }
        let parent = item(1, "More", children: [menu(children)])
        #expect((MenuBarMenuEntry.entries(of: menu([parent, item(2)])) != nil) == accepted)
    }

    @Test("System items and the input menu keep their original menu", arguments: [
        ("com.example.app", true),
        (MenuBarRowProcess.inputMenuBundle, false),
        (MenuBarSystemItem.agentBundle, false)
    ])
    func rebuildableItems(bundle: String, expected: Bool) {
        let item = MenuBarRowItem(bundle: bundle, key: "menu", pid: 42, name: "Example", display: 1)
        #expect(item.canRebuildMenu == expected)
    }

    // MARK: Before a press

    @Test func snapshotFindsNestedEntry() {
        let nested = MenuBarMenuEntry(id: 3, kind: .item, title: "Open")
        let snapshot = MenuBarMenuSnapshot(id: UUID(), entries: [
            .init(id: 1, kind: .submenu, title: "More", children: [nested])
        ])
        #expect(snapshot.entry(3) == nested)
        #expect(snapshot.entry(4) == nil)
    }

    struct PressCase: Sendable {
        var kind = MenuBarMenuEntry.Kind.item
        var wasEnabled = true
        var title: String? = "Open"
        var enabled: Bool? = true
        var accepted = false
    }

    @Test("A press needs the same title and an enabled item", arguments: [
        PressCase(accepted: true),
        PressCase(title: "Close"),
        PressCase(title: nil),
        PressCase(enabled: false),
        PressCase(enabled: nil),
        PressCase(wasEnabled: false),
        PressCase(kind: .submenu),
        PressCase(kind: .label)
    ])
    func revalidatesBeforePress(value: PressCase) {
        let entry = MenuBarMenuEntry(id: 1, kind: value.kind, title: "Open", enabled: value.wasEnabled)
        #expect(entry.accepts(title: value.title, enabled: value.enabled) == value.accepted)
    }
}
