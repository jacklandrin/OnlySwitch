import CoreGraphics

/// Thousandths of the window's picture, 0...1000 from its top-left corner.
public struct ScreenGuidePoint: Equatable, Sendable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) { self.x = x; self.y = y }

    /// In global top-left coordinates, for a window with this frame.
    public func location(in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + frame.width * CGFloat(x) / 1000, y: frame.minY + frame.height * CGFloat(y) / 1000)
    }
}

/// What a pointer step may consist of at most. Anything else is a bad step.
public enum ScreenGuidePointerLimits {
    public static let coordinates = 0...1000
    public static let clicks = 1...2
    public static let strokes = 1...60
    public static let pointsPerStroke = 1...200
    public static let points = 3000
}

public extension ScreenGuideOperation {
    /// Drawing or clicking at places in the picture.
    var isPointer: Bool {
        switch self {
        case .click, .draw: true
        default: false
        }
    }

    /// Opening or quitting an app, which the reducer does and never the engine.
    var isAppStep: Bool {
        switch self {
        case .openApp, .quitApp: true
        default: false
        }
    }

    /// Where the pointer goes down: the click, or the start of each stroke.
    var pointerStarts: [ScreenGuidePoint] {
        switch self {
        case let .click(point, _): [point]
        case let .draw(strokes): strokes.compactMap(\.first)
        default: []
        }
    }

    /// Where a stroke lets go. What is dragged there could be dropped.
    var pointerEnds: [ScreenGuidePoint] {
        if case let .draw(strokes) = self { strokes.compactMap(\.last) } else { [] }
    }
}

public extension ScreenGuideActPolicy {
    /// Judges one place where the pointer goes down, from what Accessibility finds there, or nil when it finds nothing.
    /// Evaluated for the proposal and again right before acting. The step carries the model's own label.
    /// `.block(.notCanvas)` does not end a run: the step counts as failed and the window is looked at again.
    static func pointerVerdict(
        for step: ScreenGuideStep, on facts: ScreenGuideElementFacts?, targetPID: Int32
    ) -> ScreenGuideActVerdict {
        if let facts {
            if facts.pid != targetPID { return .block(.otherProcess) }
            if facts.isSecure { return .block(.password) }
        }
        // The model's words for the place can only raise the risk.
        var said = ScreenGuideElementFacts(pid: targetPID, role: "AXButton", frame: .zero)
        said.labels = step.facts.labels
        let risks = risks(of: said).union(facts.map { risks(of: $0) } ?? [])
        if risks.contains(.password) { return .block(.password) }
        if risks.contains(.payment) || isPrice(said) || facts.map(isPrice) == true { return .block(.payment) }
        if risks.contains(.permission) { return .block(.permission) }
        if let facts, facts.isDisabled { return .block(.disabled) }
        // A stroke is a drag: on a control it would work it, and on a file or a message it would move it.
        if case .draw = step.operation, let facts, !canvasRoles.contains(facts.role) || facts.isInCollection { return .block(.notCanvas) }

        let deletes = risks.contains(.delete)
            || step.mayDelete && ScreenGuideDeletion.isMeant(by: [said, facts].compactMap(\.self).flatMap(names))
        if deletes, !step.mayDelete || ![said, facts].compactMap(\.self).allSatisfy(deletionMayBeConfirmed) { return .handOver(.deletes) }
        if risks.contains(.send) { return .handOver(.sends) }
        if risks.contains(.signOut) { return .handOver(.signsOut) }
        if facts?.subrole == "AXCloseButton" || risks.contains(.close) { return .handOver(.closes) }
        if let facts, ["AXPopUpButton", "AXMenuButton", "AXMenuBarItem"].contains(facts.role) { return .handOver(.opensMenu) }
        if let scheme = facts?.link?.scheme?.lowercased(), !["http", "https"].contains(scheme) { return .handOver(.opensApp) }
        let deletion: [ScreenGuideActWarning] = deletes ? [.deletes] : []
        guard case .click = step.operation else { return .allow(deletion) }
        // A canvas seldom has a name.
        guard let facts, !facts.name.isEmpty else { return .allow([.unnamedPoint] + deletion) }
        return .allow((facts.isDefaultButton ? [.defaultButton] : []) + deletion)
    }

    /// Whether a stroke may end there. Judged only right before drawing. Drawn shapes and texts on a canvas are fine.
    static func mayEndStroke(on facts: ScreenGuideElementFacts?, targetPID: Int32) -> Bool {
        guard let facts else { return true }
        return facts.pid == targetPID && !facts.isSecure && !facts.isInCollection && !controlRoles.contains(facts.role)
            && risks(of: facts).isEmpty
    }

    /// The numbers of the strokes that begin on something else than a canvas, counted from 1.
    static func strokesOffCanvas(_ step: ScreenGuideStep) -> [Int] {
        step.pointed.enumerated().filter { pointed in
            pointed.element.map { pointerVerdict(for: step, on: $0, targetPID: $0.pid) == .block(.notCanvas) } == true
        }.map { $0.offset + 1 }
    }

    /// Everything else is a control, or something that can be dragged.
    internal static var canvasRoles: Set<String> {
        ["AXGroup", "AXScrollArea", "AXLayoutArea", "AXLayoutItem", "AXImage", "AXUnknown", "AXWindow", "AXSplitGroup"]
    }

    private static var controlRoles: Set<String> {
        [
            "AXButton", "AXTextField", "AXTextArea", "AXComboBox", "AXMenuItem", "AXMenuBarItem", "AXMenuButton", "AXPopUpButton",
            "AXCheckBox", "AXRadioButton", "AXLink", "AXSlider", "AXScrollBar", "AXDisclosureTriangle", "AXIncrementor", "AXDockItem",
        ]
    }
}

extension ScreenGuideStep {
    var isOnDisabled: Bool { facts.isDisabled || pointed.contains { $0?.isDisabled == true } }
    /// An item that is marked as disabled is clicked instead of pressed.
    var isClick: Bool { if case .click = operation { true } else { operation == .press && facts.isDisabledItem } }
    /// The outcome when a step fails before anything is done.
    var failure: ScreenGuideStepOutcome { if case .draw = operation, !isOnDisabled { .notCanvas } else { .failed } }
}

extension ScreenGuideActStepValidator {
    /// The second half for a pointer step: `pointed` is what lies under each place where the pointer goes down, in order.
    /// The most careful verdict counts. The decided step carries `pointed`, which is what the user is shown.
    static func decide(
        _ step: ScreenGuideStep, isRisky: Bool, pointed: [ScreenGuideElementFacts?], targetPID: Int32
    ) -> ScreenGuideStepDecision {
        guard pointed.count == step.operation.pointerStarts.count else { return .end(.windowUnavailable) }
        var step = step
        step.pointed = pointed
        let verdicts = pointed.map { ScreenGuideActPolicy.pointerVerdict(for: step, on: $0, targetPID: targetPID) }
        var handOver: ScreenGuideHandOver?
        var warnings: [ScreenGuideActWarning] = []
        var isFailed = false
        for verdict in verdicts {
            switch verdict {
            case .block(.notCanvas), .block(.disabled): isFailed = true
            case let .block(block): return .end(.blocked(block))
            case let .handOver(reason): handOver = handOver ?? reason
            case let .allow(found): warnings += found.filter { !warnings.contains($0) }
            }
        }
        if isFailed { return .fail(step) }
        if let handOver { return .handOver(step, handOver) }
        return isRisky && !warnings.contains(.deletes) ? .handOver(step, .risky) : .confirm(step, warnings)
    }
}
