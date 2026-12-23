import CoreGraphics
@testable import ScreenGuide

/// A made-up app with pid 42 whose window 7 has one button.
enum TeachFixture {
    static let highlight = CGRect(x: 10, y: 10, width: 80, height: 24)
    static let scene = ScreenGuideTeachScene(pid: 42, title: "Untitled", windows: [7], menus: ["Apple", "Notes", "File"])

    static func surroundings(
        pid: Int32 = 42, app: String = "Notes", window: UInt32? = 7, bundle: String? = "com.apple.Notes", secret: Bool = false
    ) -> ScreenGuideTeachSurroundings {
        ScreenGuideTeachSurroundings(
            context: pid == 0 ? nil : ScreenGuideContext(pid: pid, appName: app, windowID: window, displayID: 1),
            bundleID: bundle, isSecureInputOn: secret
        )
    }

    static func step(
        _ instruction: String = "Click New", text: Bool = false, highlight: CGRect? = highlight, windowFrame: CGRect? = ActFixture.frame,
        scene: ScreenGuideTeachScene = scene
    ) -> ScreenGuideTeachStep {
        ScreenGuideTeachStep(
            instruction: instruction, appName: "Notes",
            aim: ScreenGuideTeachAim(name: "New", isText: text, highlight: highlight, windowFrame: windowFrame),
            needsCaution: false, scene: scene
        )
    }

    static func control(_ contents: Int = 0, enabled: Bool = true, focused: Bool = false, frame: CGRect = highlight) -> ScreenGuideTeachSnapshot.Target {
        .found(.init(contents: contents, isEnabled: enabled, isFocused: focused, frame: frame))
    }

    static func snapshot(
        _ surroundings: ScreenGuideTeachSurroundings = surroundings(), title: String? = "Untitled", windows: Set<UInt32> = [7],
        frame: CGRect? = ActFixture.frame, menus: Int = 0, target: ScreenGuideTeachSnapshot.Target = control(), clicks: [CGPoint] = []
    ) -> ScreenGuideTeachSnapshot {
        ScreenGuideTeachSnapshot(
            surroundings: surroundings, title: title, windows: windows, windowFrame: frame, openMenus: menus, target: target, clicks: clicks
        )
    }
}
