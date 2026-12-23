import ApplicationServices
import ComposableArchitecture
@testable import ScreenGuide
import Testing
@testable import AppFeature

struct ScreenGuideTeachEyeTests {
    private let ax = FakeAX()
    private let environment = LockIsolated((pid: Int32(42), bundle: "com.apple.TextEdit", trusted: true, secure: false))
    private let onScreen = LockIsolated([ScreenGuideWindows.Window(id: 7, frame: Self.window)])
    private static let window = CGRect(x: 0, y: 0, width: 800, height: 600)
    private static let context = ScreenGuideContext(pid: 42, appName: "TextEdit", windowID: 7, displayID: 1)

    /// 1 is the window with a button (2), a text field (3) and a password (4); 10 is the menu bar.
    init() {
        ax.put(0, kAXWindowsAttribute, .nodes([1]))
        ax.put(0, kAXMenuBarAttribute, .node(10))
        ax.add(1, kAXWindowRole, "Untitled", in: 99, frame: Self.window)
        ax.add(2, kAXButtonRole, "New", in: 1, actions: ["AXPress"])
        ax.add(3, kAXTextFieldRole, "Search", in: 1, frame: CGRect(x: 20, y: 60, width: 80, height: 20), settable: [kAXValueAttribute])
        ax.put(3, kAXValueAttribute, .text("ab"))
        ax.add(4, kAXTextFieldRole, "Secret", in: 1)
        ax.put(4, kAXSubroleAttribute, .text(kAXSecureTextFieldSubrole))
        ax.put(4, kAXValueAttribute, .text("secret"))
        ax.add(10, kAXMenuBarRole, in: 99)
        ax.add(11, kAXMenuBarItemRole, "Apple", in: 10)
        ax.add(12, kAXMenuBarItemRole, "File", in: 10, frame: CGRect(x: 90, y: 0, width: 40, height: 30))
        ax.add(13, kAXMenuRole, in: 12)
        ax.add(14, kAXMenuItemRole, "Private Page", in: 13)
    }

    private func eye() -> ScreenGuideTeachEye<FakeAX> {
        ScreenGuideTeachEye(
            reader: ax,
            environment: { [environment] in
                let now = environment.value
                var context = Self.context
                context.pid = now.pid
                return .init(context: context, bundleID: now.bundle, isTrusted: now.trusted, isSecureInputOn: now.secure)
            },
            windows: { [onScreen] _ in onScreen.value }, openMenus: { _ in 0 }
        )
    }

    private func aim(_ label: String, confident: Bool = false, _ eye: ScreenGuideTeachEye<FakeAX>) async -> ScreenGuideTeachAim {
        let hint = ScreenGuideTargetHint(label: label, box: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1), isConfident: confident)
        return await eye.aim(.init(instruction: "", target: hint), Self.context, captured: Self.window)
    }

    @Test func pointsAtControlsAndMenusAndChangesNothing() async {
        let eye = eye()
        let scene = await eye.scene(Self.context)
        #expect(scene == ScreenGuideTeachScene(pid: 42, title: "Untitled", windows: [7], windowID: 7, menus: ["Apple", "File"]))
        let button = await aim("New", eye)
        #expect(button.name == "New" && button.highlight == CGRect(x: 20, y: 20, width: 80, height: 20) && button.windowFrame == Self.window)
        #expect(await aim("Search", eye).isText)
        let menu = await eye.aim(.init(instruction: "", menu: "file"), Self.context, captured: Self.window)
        #expect(menu == ScreenGuideTeachAim(name: "File", highlight: CGRect(x: 90, y: 0, width: 40, height: 30)))
        #expect(ax.calls.value.isEmpty && ax.secretReads.value == 0)
    }

    @Test func withoutAccessibilityOnlyASureLocationCounts() async {
        environment.withValue { $0.trusted = false }
        let eye = eye()
        #expect(await eye.scene(Self.context).title == nil)
        #expect(await aim("New", eye) == ScreenGuideTeachAim())
        #expect(await aim("New", confident: true, eye).highlight == CGRect(x: 400, y: 300, width: 80, height: 60))
        let snapshot = await eye.snapshot(clicks: [.zero])
        #expect(snapshot.target == .unknown && snapshot.windowFrame == Self.window && snapshot.clicks == [.zero])
    }

    @Test func snapshotsTellChangesFromSilence() async {
        let eye = eye()
        _ = await eye.scene(Self.context)
        _ = await aim("Search", eye)
        let before = await eye.snapshot(clicks: [])
        #expect(await eye.snapshot(clicks: []) == before)
        ax.put(3, kAXValueAttribute, .text("abc"))
        #expect(await eye.snapshot(clicks: []).target != before.target)
        ax.silent.setValue([1, 3])
        let silent = await eye.snapshot(clicks: [])
        #expect(silent.target == .unknown && silent.title == nil)
        ax.silent.setValue([])
        ax.elements.withValue { $0[3] = nil }
        #expect(await eye.snapshot(clicks: []).target == .gone)
    }

    @Test func placingTheCursorIsNoChangeUnlessTheTextIsTooLongToRead() async {
        let eye = eye()
        _ = await eye.scene(Self.context)
        _ = await aim("Search", eye)
        let before = await eye.snapshot(clicks: [])
        ax.put(3, kAXSelectedTextRangeAttribute, .range(2..<2))
        #expect(await eye.snapshot(clicks: []).target == before.target)
        ax.put(3, kAXNumberOfCharactersAttribute, .number(20_000))
        let long = await eye.snapshot(clicks: [])
        ax.put(3, kAXSelectedTextRangeAttribute, .range(3..<3))
        #expect(await eye.snapshot(clicks: []).target != long.target)
    }

    @Test func aShownPasswordIsKnownByTheLabelBesideIt() async {
        ax.add(5, kAXStaticTextRole, in: 1)
        ax.put(5, kAXValueAttribute, .text("Password:"))
        ax.put(3, kAXTitleAttribute, .text(""))
        ax.put(3, kAXTitleUIElementAttribute, .node(5))
        ax.put(0, kAXFocusedUIElementAttribute, .node(3))
        #expect(await eye().surroundings().isSecretFocused)
        ax.put(5, kAXValueAttribute, .text("Name:"))
        #expect(await eye().surroundings().isSecretFocused == false)
    }

    @Test func aFocusedPasswordStopsEverything() async {
        let eye = eye()
        _ = await eye.scene(Self.context)
        _ = await aim("New", eye)
        ax.put(0, kAXFocusedUIElementAttribute, .node(3))
        #expect(await eye.surroundings().isSecretFocused == false)
        ax.put(0, kAXFocusedUIElementAttribute, .node(4))
        let snapshot = await eye.snapshot(clicks: [.zero])
        #expect(snapshot.surroundings.isSecretFocused && snapshot.title == nil && snapshot.windows.isEmpty && snapshot.clicks.isEmpty)
        // A password that is being shown.
        ax.put(3, kAXTitleAttribute, .text("Password"))
        ax.put(0, kAXFocusedUIElementAttribute, .node(3))
        #expect(await eye.surroundings().isSecretFocused)
        #expect(ax.secretReads.value == 0)
    }

    @Test func deniedAppsAndOnlySwitchAreNotRead() async {
        ax.put(0, kAXFocusedUIElementAttribute, .node(4))
        environment.withValue { $0.bundle = "com.apple.keychainaccess" }
        #expect(await eye().surroundings().isSecretFocused == false)
        environment.withValue { $0 = (0, "own", true, false) }
        #expect(await eye().surroundings().context == nil)
    }

    @Test func findsOpenMenusByTheirLevel() {
        let windows: [[String: Any]] = [(5, 101), (5, 0), (6, 101), (5, 101)].map {
            [kCGWindowOwnerPID as String: $0.0, kCGWindowLayer as String: $0.1]
        }
        #expect(ScreenGuideWindows.openMenus(of: 5, in: windows) == 2)
    }
}
