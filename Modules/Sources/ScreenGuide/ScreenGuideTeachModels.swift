import CoreGraphics
import Foundation

/// What is in front right now, as far as it decides whether a lesson may look at all.
public struct ScreenGuideTeachSurroundings: Equatable, Sendable {
    /// Nil while OnlySwitch itself is in front.
    public var context: ScreenGuideContext?
    public var bundleID: String?
    public var isSecureInputOn: Bool
    /// The keyboard focus is in a field for a password or code.
    public var isSecretFocused: Bool

    public init(context: ScreenGuideContext?, bundleID: String?, isSecureInputOn: Bool = false, isSecretFocused: Bool = false) {
        self.context = context; self.bundleID = bundleID
        self.isSecureInputOn = isSecureInputOn; self.isSecretFocused = isSecretFocused
    }
}

/// The front window when its picture was taken.
public struct ScreenGuideTeachScene: Equatable, Sendable {
    public var pid: Int32
    /// Nil when the app did not say.
    public var title: String?
    public var windows: Set<UInt32>
    /// The one in the picture.
    public var windowID: UInt32?
    /// Titles in the menu bar, never the commands below them.
    public var menus: [String]

    public init(pid: Int32, title: String?, windows: Set<UInt32>, windowID: UInt32? = nil, menus: [String] = []) {
        self.pid = pid; self.title = title; self.windows = windows; self.windowID = windowID; self.menus = menus
    }
}

/// The control a step points at.
public struct ScreenGuideTeachAim: Equatable, Sendable {
    /// The name Accessibility gives, or nil when only the picture tells where the control is.
    public var name: String?
    public var roleDescription: String
    /// Typing changes it, so it needs more patience than a button.
    public var isText: Bool
    /// Global top-left coordinates.
    public var highlight: CGRect?
    /// Of the window the highlight belongs to, or nil for the menu bar.
    public var windowFrame: CGRect?

    public init(
        name: String? = nil, roleDescription: String = "", isText: Bool = false, highlight: CGRect? = nil, windowFrame: CGRect? = nil
    ) {
        self.name = name; self.roleDescription = roleDescription; self.isText = isText
        self.highlight = highlight; self.windowFrame = windowFrame
    }
}

/// Everything that is watched between two pictures. Read on this Mac and never sent.
public struct ScreenGuideTeachSnapshot: Equatable, Sendable {
    public struct Control: Equatable, Sendable {
        /// Tells contents apart without holding them.
        public var contents: Int
        public var isEnabled: Bool
        public var isFocused: Bool
        public var frame: CGRect

        public init(contents: Int, isEnabled: Bool, isFocused: Bool, frame: CGRect) {
            self.contents = contents; self.isEnabled = isEnabled; self.isFocused = isFocused; self.frame = frame
        }
    }

    public enum Target: Equatable, Sendable {
        case found(Control)
        case gone
        /// There is none, or its app did not answer, which says nothing.
        case unknown
    }

    public var surroundings: ScreenGuideTeachSurroundings
    /// Nil when the app did not say.
    public var title: String?
    public var windows: Set<UInt32>
    public var windowFrame: CGRect?
    public var openMenus: Int
    public var target: Target
    /// Where the user clicked in other apps since the last snapshot, in global top-left coordinates.
    public var clicks: [CGPoint]

    public init(
        surroundings: ScreenGuideTeachSurroundings, title: String? = nil, windows: Set<UInt32> = [], windowFrame: CGRect? = nil,
        openMenus: Int = 0, target: Target = .unknown, clicks: [CGPoint] = []
    ) {
        self.surroundings = surroundings; self.title = title; self.windows = windows; self.windowFrame = windowFrame
        self.openMenus = openMenus; self.target = target; self.clicks = clicks
    }
}

/// One thing for the user to do.
public struct ScreenGuideTeachStep: Equatable, Sendable {
    /// The model's words.
    public var instruction: String
    public var appName: String
    public var aim: ScreenGuideTeachAim
    /// It can delete, send, pay for, allow or change something important.
    public var needsCaution: Bool
    var scene: ScreenGuideTeachScene

    public init(
        instruction: String, appName: String, aim: ScreenGuideTeachAim, needsCaution: Bool, scene: ScreenGuideTeachScene
    ) {
        self.instruction = instruction; self.appName = appName; self.aim = aim
        self.needsCaution = needsCaution; self.scene = scene
    }

    /// Nothing visible came of it: the same step for the same screen.
    func isRepeated(by next: Self) -> Bool {
        instruction == next.instruction && aim.name == next.aim.name
            && (scene.pid, scene.title, scene.windows, scene.windowID)
            == (next.scene.pid, next.scene.title, next.scene.windows, next.scene.windowID)
    }
}

/// Why no picture is taken. Except where noted, only Next goes on.
public enum ScreenGuideTeachPause: Equatable, Sendable {
    case secret, deniedApp
    /// These two go on by themselves when another window comes to the front.
    case ownApp, noWindow
    case failed(ScreenGuideFailure)

    var endsByItself: Bool { self == .ownApp || self == .noWindow }
}

public enum ScreenGuideTeachEnd: Error, Equatable, Sendable {
    /// The model's own judgement, never a verified result.
    case done(String)
    case cannot(String)
    case stopped, expired, noProgress, stepLimit, timeLimit, notAllowed
}
