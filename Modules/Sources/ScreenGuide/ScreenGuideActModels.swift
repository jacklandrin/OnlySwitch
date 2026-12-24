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
    /// What a dialog around the control says.
    public var dialogTexts: [String] = []
    public var link: URL?
    /// Global top-left coordinates. A closed menu's item has the frame of its menu bar title.
    public var frame: CGRect

    public init(pid: Int32, role: String, frame: CGRect) { self.pid = pid; self.role = role; self.frame = frame }

    public var name: String { ([placeholder] + labels.reversed()).last { !$0.isEmpty } ?? "" }
    public var isSecure: Bool { subrole == "AXSecureTextField" || role == "AXSecureTextField" }
    public var isText: Bool { ["AXTextField", "AXTextArea", "AXComboBox"].contains(role) }
    public var isMenuItem: Bool { role == "AXMenuItem" }
    public var canPress: Bool { actions.contains("AXPress") }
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

    /// What Accessibility said. A blinking caret would make each picture different.
    func looksLike(_ other: Self) -> Bool { windowTitle == other.windowTitle && elements == other.elements }
}

/// The complete list of things a run can do. Each is one Accessibility call.
public enum ScreenGuideOperation: Equatable, Sendable {
    case press
    case choose
    case focus
    case replaceText(String)
    case insertText(String)
    case reveal
    case page(up: Bool)

    /// Changes nothing, so it needs neither a confirmation nor a preview.
    var isScrolling: Bool {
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
    /// Exactly what the user was shown.
    public var facts: ScreenGuideElementFacts

    public init(
        generation: Int, index: Int = 0, elementID: Int, operation: ScreenGuideOperation, facts: ScreenGuideElementFacts
    ) {
        self.generation = generation; self.index = index; self.elementID = elementID; self.operation = operation; self.facts = facts
    }

    func isSameRequest(as other: Self) -> Bool { operation == other.operation && facts == other.facts }
}

/// Only what was observed. None of these says that the goal was reached.
public enum ScreenGuideStepOutcome: String, Equatable, Sendable, CaseIterable {
    case textMatches, changed, gone, windowChanged, focused, scrolled, unconfirmed, failed, leftToUser, notDone
}

/// A step that was attempted or left to the user.
public struct ScreenGuideActRecord: Equatable, Sendable, Identifiable {
    public var id: ScreenGuideStep.ID { step.id }
    public var step: ScreenGuideStep
    public var outcome: ScreenGuideStepOutcome
    /// False when the call was not answered with success, so it may still take effect later.
    public var wasAnswered = true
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
}

/// Ends the run.
public enum ScreenGuideActBlock: String, Error, Equatable, Sendable, CaseIterable {
    case noAccess, leftApp, deniedApp, secureInput, otherProcess, disabled, password, payment, permission
}

/// Shown to the user to do by hand.
public enum ScreenGuideHandOver: String, Equatable, Sendable, CaseIterable {
    case deletes, sends, signsOut, closes, unnamed, opensMenu, replacesText, opensApp, risky
}

public enum ScreenGuideActWarning: String, Equatable, Sendable, CaseIterable {
    case defaultButton, unnamedField, mayRepeat
}

public enum ScreenGuideActEnd: Error, Equatable, Sendable {
    /// The model's own judgement, never a verified result.
    case done(String)
    case cannot(String)
    case stopped, expired, badStep, unavailableStep, noProgress, stepLimit, timeLimit, modelTimedOut, notAllowed, windowUnavailable
    case blocked(ScreenGuideActBlock)
    case model(ScreenGuideFailure)
}
