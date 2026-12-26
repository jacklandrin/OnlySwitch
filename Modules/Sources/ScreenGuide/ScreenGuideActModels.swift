import CoreGraphics
import Foundation

/// What Accessibility reports about one control. Read twice: when it is shown to the user and again before acting.
public struct ScreenGuideElementFacts: Equatable, Sendable {
    public var pid: Int32
    public var role: String
    public var subrole = ""
    /// The app's own localized word for the role, such as "button".
    public var roleDescription = ""
    public var labels: [String] = []
    public var placeholder = ""
    public var identifier = ""
    /// Nil when there is none, when it is secret, or when it is too long to read.
    public var value: String?
    public var hasLongValue = false
    public var isEnabled = true
    public var isFocused = false
    public var isValueSettable = false
    public var isFocusSettable = false
    public var isDefaultButton = false
    public var isCancelButton = false
    /// The caret or selection of a text field, in UTF-16 units.
    public var selection: Range<Int>?
    public var actions: Set<String> = []
    /// Titled containers or menus around the control, outermost first.
    public var path: [String] = []
    /// The names of the controls whose menu or popover it is in, outermost first. Empty names are unknown ones. The menus of
    /// the menu bar are in `path`.
    public var openers: [String] = []
    /// Only looked up for a button that is named like the Share button.
    public var isInToolbar = false
    /// What a dialog around the control says.
    public var dialogTexts: [String] = []
    public var link: URL?
    /// A row, cell or item of a list, which a stroke would drag. Only looked up under a stroke, and for a picture, group or cell
    /// that is marked as disabled. There it has to lie directly in the list or grid.
    public var isInCollection = false
    /// Global top-left coordinates. A closed menu's item has the frame of its menu bar title.
    public var frame: CGRect

    public init(pid: Int32, role: String, frame: CGRect) { self.pid = pid; self.role = role; self.frame = frame }

    public var name: String { ([placeholder] + labels.reversed()).last { !$0.isEmpty } ?? "" }
    public var isSecure: Bool { subrole == "AXSecureTextField" || role == "AXSecureTextField" }
    public var isText: Bool { ["AXTextField", "AXTextArea", "AXComboBox"].contains(role) }
    public var isMenuItem: Bool { role == "AXMenuItem" }
    public var canPress: Bool { actions.contains("AXPress") }
    /// What holds contents that move, such as a web page.
    var isPage: Bool { ["AXScrollArea", "AXWebArea"].contains(role) }
    /// Whether it can move by a page. Web pages, as in Safari, do not offer that, but the wheel moves them.
    public func canPage(up: Bool) -> Bool {
        let offered = actions.intersection([Self.pageAction(up: true), Self.pageAction(up: false)])
        guard offered.isEmpty else { return offered.contains(Self.pageAction(up: up)) }
        return isPage && actions.contains("AXScrollToVisible")
    }
    public static func pageAction(up: Bool) -> String { up ? "AXScrollUpByPage" : "AXScrollDownByPage" }
    /// Photos marks every photo in its grid as disabled and offers to press it all the same. Such an item can be clicked.
    /// Buttons, menu items, rows and fields that are marked as disabled are.
    public var isDisabledItem: Bool { !isEnabled && isInCollection && canPress && Self.itemRoles.contains(role) }
    /// Marked as disabled, and believed.
    public var isDisabled: Bool { !isEnabled && !isDisabledItem }
    public static let itemRoles: Set<String> = ["AXGroup", "AXImage", "AXCell"]
}

public struct ScreenGuideActElement: Equatable, Sendable {
    /// Valid only within one observation.
    public var id: Int
    public var facts: ScreenGuideElementFacts

    public init(id: Int, facts: ScreenGuideElementFacts) { self.id = id; self.facts = facts }
}

public struct ScreenGuideObservation: Equatable, Sendable {
    /// Read from the running app each time. Nil when it cannot be identified. Never sent.
    public var bundleID: String?
    public var windowID: UInt32
    public var windowFrame: CGRect
    public var windowTitle: String
    public var elements: [ScreenGuideActElement]
    /// Some controls were left out, or the app describes very few of them.
    public var isPartial: Bool
    /// The window shows a web page, whose controls say little about what it looks like.
    public var hasWebArea: Bool

    public init(
        windowID: UInt32, windowFrame: CGRect, windowTitle: String, elements: [ScreenGuideActElement],
        isPartial: Bool = false, bundleID: String? = nil, hasWebArea: Bool = false
    ) {
        self.windowID = windowID; self.windowFrame = windowFrame; self.windowTitle = windowTitle
        self.elements = elements; self.isPartial = isPartial; self.bundleID = bundleID; self.hasWebArea = hasWebArea
    }

    /// Stands for an app that cannot be operated: a denied one, OnlySwitch itself, or one without a window. Nothing about
    /// it was read, so only opening and quitting apps is possible.
    static let empty = Self(windowID: 0, windowFrame: .zero, windowTitle: "", elements: [])
    var hasApp: Bool { windowID != 0 }

    /// What Accessibility said. A blinking caret would make each picture different.
    func looksLike(_ other: Self) -> Bool { windowTitle == other.windowTitle && elements == other.elements }
}

/// The complete list of things a run can do. Each is one Accessibility call, one app opened or quit, or one use of the pointer.
public enum ScreenGuideOperation: Equatable, Sendable {
    case press
    case choose
    case focus
    /// What Return does in a field of one line, such as searching for what is in it.
    case submit
    case replaceText(String)
    case insertText(String)
    case reveal
    case page(up: Bool)
    /// The name the model gave.
    case openApp(String)
    case quitApp(String)
    /// Once or twice.
    case click(ScreenGuidePoint, count: Int)
    /// Strokes, each with the points it goes through.
    case draw([[ScreenGuidePoint]])

    /// Changes nothing, so it needs neither a confirmation nor a preview.
    public var isScrolling: Bool {
        switch self {
        case .reveal, .page: true
        default: false
        }
    }
    public var text: String? {
        switch self {
        case let .replaceText(text), let .insertText(text): text
        default: nil
        }
    }
}

public struct ScreenGuideStep: Equatable, Sendable {
    /// Binds a button, timer or result to exactly one step.
    public struct ID: Hashable, Sendable {
        public var generation: Int
        public var index: Int

        public init(_ generation: Int, _ index: Int = 0) { self.generation = generation; self.index = index }
    }

    /// The observation the element belongs to.
    public var generation: Int
    /// The step's place in the reply to that observation.
    public var index: Int
    public var id: ID { ID(generation, index) }
    public var elementID: Int
    public var operation: ScreenGuideOperation
    /// Exactly what the user was shown. A step without an element has the id 0 and no role: for an app the model's name of
    /// it as the label, for the pointer the rectangle it covers and, for a click, the model's label.
    public var facts: ScreenGuideElementFacts
    /// For a pointer step, what Accessibility found at each place where the pointer goes down when the step was proposed.
    public var pointed: [ScreenGuideElementFacts?] = []
    /// The user's own words ask for a deletion, so "Clear" and the like count as one.
    public var mayDelete = false
    /// The serious warnings the user has seen and confirmed. The engine does nothing that has another one.
    public var confirmed: Set<ScreenGuideActWarning> = []

    public init(
        generation: Int, index: Int = 0, elementID: Int, operation: ScreenGuideOperation, facts: ScreenGuideElementFacts
    ) {
        self.generation = generation; self.index = index; self.elementID = elementID; self.operation = operation; self.facts = facts
    }

    /// Whether the user knew of everything serious that is known now.
    public func hasConfirmed(_ warnings: [ScreenGuideActWarning]) -> Bool { warnings.allSatisfy { !$0.isSerious || confirmed.contains($0) } }

    /// The text the user has to see before confirming: what is typed, or what a field is submitted with.
    public var shownText: String? { operation == .submit ? facts.value : operation.text }

    func isSameRequest(as other: Self) -> Bool { operation == other.operation && facts == other.facts }
}

/// Only what was observed. None of these says that the goal was reached.
public enum ScreenGuideStepOutcome: String, Equatable, Sendable, CaseIterable {
    case textMatches, changed, gone, windowChanged, focused, scrolled, unconfirmed, failed, leftToUser, notDone
    case appOpened, appQuit, noSuchApp, deniedApp
    /// Done, but the result was not checked.
    case clicked, drawn
    /// Nothing was drawn, because a stroke would have begun or ended on something else than a canvas.
    case notCanvas
    /// Scrolling was tried, and everything stayed where it was.
    case notMoved
}

/// A step that was attempted or left to the user.
public struct ScreenGuideActRecord: Equatable, Sendable, Identifiable {
    public var id: ScreenGuideStep.ID { step.id }
    public var step: ScreenGuideStep
    public var outcome: ScreenGuideStepOutcome
    /// False when the call was not answered with success, so it may still take effect later.
    public var wasAnswered = true
    /// How many messages of the user there were when the step was taken.
    public var message = 1
}

public enum ScreenGuideStepResult: Equatable, Sendable {
    case performed(ScreenGuideStepOutcome)
    /// The call returned an error that may still have taken effect.
    case unanswered(ScreenGuideStepOutcome)
    /// Something differs from what the user confirmed. Nothing was done.
    case stale
    case refused(ScreenGuideActBlock)
    case handOver(ScreenGuideHandOver)
    /// The run was stopped first. Nothing was done.
    case skipped
    /// The user moved the mouse. Some of it may have been done.
    case userTookOver
    /// An app was opened or quit, or not. With what is in front now, if the run goes on there.
    case switched(ScreenGuideStepOutcome, ScreenGuideContext?)
}

/// Ends the run, except `notCanvas`: there the step has failed, and the window is looked at again.
public enum ScreenGuideActBlock: String, Error, Equatable, Sendable, CaseIterable {
    case noAccess, leftApp, deniedApp, secureInput, otherProcess, disabled, password, payment, permission, notCanvas
}

/// Shown to the user to do by hand. The user decided that everything else is confirmed instead.
public enum ScreenGuideHandOver: String, Equatable, Sendable, CaseIterable {
    /// Gone for good.
    case deletes
    /// In a web browser, whose menus are never read, or when a menu that closed cannot be opened again.
    case opensMenu
}

public enum ScreenGuideActWarning: String, Equatable, Sendable, CaseIterable {
    case defaultButton, unnamedField, mayRepeat
    /// The user asked for it. Such a step never runs without a confirmation.
    case deletes
    /// Nothing with a name is at the place to click. Does not keep a step from running without asking.
    case unnamedPoint
    case sends, closes, unnamed, replacesText, changesWallpaper
    /// Everything else that needs the user's judgement, also in the model's opinion.
    case risky

    /// Such a step was once left to the user. It takes a clear yes, whatever the settings say.
    public var isSerious: Bool {
        switch self {
        case .deletes, .sends, .closes, .unnamed, .replacesText, .changesWallpaper, .risky: true
        case .defaultButton, .unnamedField, .mayRepeat, .unnamedPoint: false
        }
    }
}

public enum ScreenGuideActEnd: Error, Equatable, Sendable {
    /// The model's own judgement, never a verified result.
    case done(String)
    case cannot(String)
    /// The task ends as a draft for a coding agent. Nothing was created.
    case delegated(ScreenGuideDelegateDraft)
    case stopped, expired, badStep, unavailableStep, noProgress, stepLimit, timeLimit, modelTimedOut, notAllowed, windowUnavailable
    /// Three apps were not found or are not allowed.
    case appUnavailable
    /// The user moved the mouse during a pointer step.
    case userTookOver
    case blocked(ScreenGuideActBlock)
    case model(ScreenGuideFailure)
}
