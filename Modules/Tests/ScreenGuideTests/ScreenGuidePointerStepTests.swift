import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// The pure rules for clicking and drawing by picture.
struct ScreenGuidePointerStepTests {
    private static let window = CGRect(x: 100, y: 50, width: 1000, height: 500)

    private func observation() -> ScreenGuideObservation {
        var observation = ActFixture.observation([ActFixture.button("New")])
        observation.windowFrame = Self.window
        return observation
    }

    /// From the model's line to the decision. A line that cannot be read is a bad step, too.
    private func decide(_ body: String) -> ScreenGuideStepDecision {
        guard let step = try? ScreenGuideActStepParser.parse(ActFixture.step(body)) else { return .end(.badStep) }
        return ScreenGuideActStepValidator.decide(step, in: observation(), generation: 3, index: 1, targetPID: 42)
    }

    private func confirmed(_ body: String) -> ScreenGuideStep? {
        if case let .confirm(step, []) = decide(body) { step } else { nil }
    }

    private static func draw(_ strokes: [[(Int, Int)]]) -> String {
        let text = strokes.map { "[" + $0.map { "[\($0.0),\($0.1)]" }.joined(separator: ",") + "]" }.joined(separator: ",")
        return #""type":"draw","strokes":[\#(text)]"#
    }

    // MARK: Places

    @Test func placesAreThousandthsOfTheWindow() {
        #expect(ScreenGuidePoint(x: 0, y: 0).location(in: Self.window) == CGPoint(x: 100, y: 50))
        #expect(ScreenGuidePoint(x: 1000, y: 1000).location(in: Self.window) == CGPoint(x: 1100, y: 550))
        #expect(ScreenGuidePoint(x: 512, y: 300).location(in: Self.window) == CGPoint(x: 612, y: 200))
        // On a display to the left of the main one.
        #expect(ScreenGuidePoint(x: 500, y: 500).location(in: CGRect(x: -800, y: -600, width: 800, height: 600)) == CGPoint(x: -400, y: -300))
    }

    // MARK: Wire format

    @Test func aClickIsRead() throws {
        let step = try #require(confirmed(#""type":"click","x":512,"y":300,"count":2,"label":"Pencil","reason":"R""#))
        #expect(step.operation == .click(ScreenGuidePoint(x: 512, y: 300), count: 2))
        #expect(step.id == ScreenGuideStep.ID(3, 1) && step.elementID == 0)
        #expect(step.facts.role == "" && step.facts.labels == ["Pencil"] && step.facts.pid == 42)
        // Large enough to be seen, and no larger than what it is about.
        #expect(step.facts.frame.contains(CGPoint(x: 612, y: 200)))
        #expect(step.facts.frame.width <= 100 && step.facts.frame.height <= 100)
    }

    @Test func aClickNeedsNoLabelAndIsSingleByDefault() {
        #expect(confirmed(#""type":"click","x":5,"y":6"#)?.operation == .click(ScreenGuidePoint(x: 5, y: 6), count: 1))
    }

    @Test func aDrawingIsRead() throws {
        let step = try #require(confirmed(#""type":"draw","strokes":[[[400,300],[420,260],[460,240]],[[500,900]]],"reason":"R""#))
        #expect(step.operation == .draw([
            [.init(x: 400, y: 300), .init(x: 420, y: 260), .init(x: 460, y: 240)], [.init(x: 500, y: 900)],
        ]))
        #expect(step.elementID == 0 && step.facts.role == "" && step.facts.labels.isEmpty)
        // Exactly what it covers, with room for the width of a pen.
        let covered = CGRect(x: 500, y: 170, width: 100, height: 330)
        #expect(step.facts.frame.insetBy(dx: -0.5, dy: -0.5).contains(covered))
        #expect(covered.insetBy(dx: -20, dy: -20).contains(step.facts.frame))
    }

    @Test(arguments: [
        #""type":"click","y":5"#, #""type":"click","x":"5","y":5"#, #""type":"click","x":5.5,"y":5"#, #""type":"click","x":5,"y":5,"element":1"#,
        #""type":"click","x":-1,"y":5"#, #""type":"click","x":5,"y":1001"#, #""type":"click","x":5,"y":5,"count":0"#,
        #""type":"click","x":5,"y":5,"count":3"#, #""type":"click","x":5,"y":5,"label":7"#, #""type":"click","x":5,"y":5,"key":"cmd""#,
        #""type":"draw""#, #""type":"draw","strokes":[]"#, #""type":"draw","strokes":[[]]"#, #""type":"draw","strokes":[[[1,2]],[]]"#,
        #""type":"draw","strokes":[[[1]]]"#, #""type":"draw","strokes":[[[1,2,3]]]"#, #""type":"draw","strokes":[[1,2]]"#,
        #""type":"draw","strokes":[[[1,2],[3,1001]]]"#, #""type":"draw","strokes":[[[1,2],[-3,4]]]"#, #""type":"draw","strokes":[[[1,2]]],"x":1"#,
    ])
    func anythingElseIsABadStep(body: String) {
        #expect(decide(body) == .end(.badStep))
        // Not because nothing is understood at all.
        #expect(confirmed(#""type":"click","x":5,"y":5"#) != nil)
    }

    @Test(arguments: [
        (60, 1, true), (61, 1, false), (1, 200, true), (1, 201, false), (15, 200, true), (16, 188, false), (16, 187, true),
    ])
    func drawingsAreLimited(strokes: Int, points: Int, isFine: Bool) {
        let body = Self.draw(Array(repeating: (0..<points).map { ($0 % 1001, 7) }, count: strokes))
        #expect((confirmed(body) != nil) == isFine)
        if !isFine { #expect(decide(body) == .end(.badStep)) }
    }

    // MARK: App steps

    @Test func anAppStepIsRead() throws {
        for (type, operation) in [("open_app", ScreenGuideOperation.openApp("Calculator")), ("quit_app", .quitApp("Calculator"))] {
            let step = try #require(confirmed(#""type":"\#(type)","name":"Calculator","reason":"R""#))
            #expect(step.operation == operation && step.elementID == 0 && step.facts.role == "" && step.facts.frame.isEmpty)
            #expect(ScreenGuideActReport.target(of: step) == "Calculator")
        }
    }

    @Test(arguments: [
        #""type":"open_app""#, #""type":"open_app","name":"""#, #""type":"open_app","name":" ""#, #""type":"open_app","name":["A","B"]"#,
        #""type":"open_app","name":"A","element":1"#, #""type":"open_app","name":"A","url":"https://a.b""#,
        #""type":"quit_app","name":"A","force":true"#, #""type":"open_app","name":"\#(String(repeating: "a", count: 101))""#,
    ])
    func aBadAppStep(body: String) {
        #expect(decide(body) == .end(.badStep))
        #expect(confirmed(#""type":"open_app","name":"A""#) != nil)
    }

    // MARK: Following each other

    @Test func onlyADrawingFollowsADrawing() {
        let facts = ScreenGuideElementFacts(pid: 42, role: "", frame: CGRect(x: 1, y: 1, width: 9, height: 9))
        func step(_ operation: ScreenGuideOperation) -> ScreenGuideStep {
            ScreenGuideStep(generation: 1, elementID: operation.isPointer ? 0 : 1, operation: operation, facts: operation.isPointer ? facts : ActFixture.field("Title"))
        }
        let draw = step(.draw([[.init(x: 1, y: 1)]])), click = step(.click(.init(x: 1, y: 1), count: 1))
        let others: [ScreenGuideOperation] = [.press, .choose, .focus, .replaceText("a"), .insertText("a"), .reveal, .page(up: true)]
        func follows(_ next: ScreenGuideStep, _ last: ScreenGuideStep) -> Bool {
            ScreenGuideActBatch.mayFollow(next, after: last, in: ActFixture.observation(ActFixture.digits))
        }
        #expect(follows(draw, draw))
        #expect(!follows(click, draw) && !follows(draw, click) && !follows(click, click))
        for other in others.map(step) {
            #expect(!follows(other, draw) && !follows(other, click) && !follows(draw, other) && !follows(click, other), "\(other.operation)")
        }
    }

    @Test func aReplyGoesOnOnlyAfterADrawing() {
        func goesOn(_ operation: ScreenGuideOperation, _ outcome: ScreenGuideStepOutcome, _ wasAnswered: Bool = true) -> Bool {
            ScreenGuideActBatch.continues(after: operation, outcome: outcome, wasAnswered: wasAnswered)
        }
        let draw = ScreenGuideOperation.draw([[.init(x: 1, y: 1)]])
        #expect(goesOn(draw, .drawn))
        #expect(!goesOn(draw, .drawn, false) && !goesOn(draw, .failed) && !goesOn(draw, .unconfirmed))
        #expect(!goesOn(.click(.init(x: 1, y: 1), count: 1), .clicked))
        #expect(!goesOn(.openApp("A"), .appOpened) && !goesOn(.quitApp("A"), .appQuit))
    }

    @Test func withoutAnAppThereIsNoPicture() {
        #expect(!ScreenGuideActPicture.isNeeded(for: .empty, records: [], unchanged: 0, wanted: false))
        #expect(!ScreenGuideActPicture.isNeeded(for: .empty, records: [], unchanged: 1, wanted: true))
    }
}

/// The "=" of a calculator is often the button for Return, too.
struct ScreenGuideEqualsKeyTests {
    private func isEquals(_ key: ScreenGuideElementFacts, among others: [ScreenGuideElementFacts] = ActFixture.digits) -> Bool {
        let step = ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: key)
        return ScreenGuideActBatch.isEqualsKey(step, in: ActFixture.observation([key] + others))
    }

    @Test func onlyTheEqualsKeyOfANumberPad() {
        #expect(isEquals(ActFixture.button("=")) && isEquals(ActFixture.button("Equals")))
        #expect(isEquals(ActFixture.button("等于") { $0.identifier = "Equals" }))
        #expect(!isEquals(ActFixture.button("=") , among: Array(ActFixture.digits.dropLast())))
        #expect(!isEquals(ActFixture.button("OK")) && !isEquals(ActFixture.button("Call")))
    }
}

/// What may be under the pointer.
struct ScreenGuidePointerPolicyTests {
    private static let place = ScreenGuidePoint(x: 500, y: 500)
    private static let drawing = ScreenGuideOperation.draw([[place, ScreenGuidePoint(x: 600, y: 500)]])

    private static func click(_ label: String = "") -> ScreenGuideStep { step(.click(place, count: 1), label) }
    private static func step(_ operation: ScreenGuideOperation, _ label: String = "") -> ScreenGuideStep {
        var facts = ScreenGuideElementFacts(pid: 42, role: "", frame: CGRect(x: 395, y: 295, width: 10, height: 10))
        facts.labels = label.isEmpty ? [] : [label]
        return ScreenGuideStep(generation: 1, elementID: 0, operation: operation, facts: facts)
    }

    private func verdict(_ step: ScreenGuideStep, _ facts: ScreenGuideElementFacts?) -> ScreenGuideActVerdict {
        ScreenGuideActPolicy.pointerVerdict(for: step, on: facts, targetPID: 42)
    }

    @Test func anOrdinaryControlMayBeClicked() {
        #expect(verdict(Self.click("Pencil"), ActFixture.button("Pencil")) == .allow([]))
        #expect(verdict(Self.click(), ActFixture.field("Title")) == .allow([]))
        #expect(verdict(Self.click(), ActFixture.button("OK") { $0.isDefaultButton = true }) == .allow([.defaultButton]))
    }

    /// On a canvas there is seldom a name. The user decided that this does not stop a run.
    @Test func nothingWithANameIsToldToTheUser() {
        #expect(verdict(Self.click("Pencil"), nil) == .allow([.unnamedPoint]))
        #expect(verdict(Self.click(), ActFixture.button("") { $0.role = "AXGroup"; $0.actions = [] }) == .allow([.unnamedPoint]))
    }

    @Test(arguments: [
        (ActFixture.field("Code") { $0.subrole = "AXSecureTextField" }, ScreenGuideActBlock.password),
        (ActFixture.field("Password"), .password), (ActFixture.button("Buy now"), .payment), (ActFixture.button("$4.99"), .payment),
        (ActFixture.button("Allow"), .permission), (ActFixture.button("New") { $0.isEnabled = false }, .disabled),
        (ActFixture.button("New") { $0.pid = 43 }, .otherProcess),
    ])
    func theseEndTheRun(facts: ScreenGuideElementFacts, block: ScreenGuideActBlock) {
        #expect(verdict(Self.click("Pencil"), facts) == .block(block))
    }

    @Test(arguments: [
        (ActFixture.button("Delete"), [ScreenGuideActWarning.deletes]), (ActFixture.button("Send"), [.sends]), (ActFixture.button("Log Out…"), [.closes]),
        (ActFixture.button("x") { $0.subrole = "AXCloseButton" }, [.closes]), (ActFixture.button("Size") { $0.role = "AXPopUpButton" }, []),
        (ActFixture.button("File") { $0.role = "AXMenuBarItem" }, []),
        (ActFixture.button("Join") { $0.link = URL(string: "zoommtg://x") }, [.risky]),
        (ActFixture.button("OK") { $0.dialogTexts = ["Delete 3 notes?"] }, [.deletes]),
        // No name of its own, but the dialog around it says enough.
        (ActFixture.button("") { $0.dialogTexts = ["Delete 3 notes?"] }, [.unnamedPoint, .deletes]),
    ])
    func theseAreConfirmed(facts: ScreenGuideElementFacts, warnings: [ScreenGuideActWarning]) {
        #expect(verdict(Self.click("Pencil"), facts) == .allow(warnings))
    }

    /// The model says what it wants to click. That can only raise the risk, also where Accessibility finds nothing.
    @Test(arguments: [("Delete", ScreenGuideActVerdict.allow([.deletes])), ("Senden", .allow([.sends])), ("退出登录", .allow([.closes])), ("Buy now", .block(.payment)), ("Password", .block(.password))])
    func theModelsLabelCounts(label: String, expected: ScreenGuideActVerdict) {
        let unnamed: ScreenGuideActVerdict = if case let .allow(warnings) = expected { .allow([.unnamedPoint] + warnings) } else { expected }
        #expect(verdict(Self.click(label), nil) == unnamed)
        #expect(verdict(Self.click(label), ActFixture.button("Pencil")) == expected)
    }

    @Test(arguments: ["AXButton", "AXTextField", "AXTextArea", "AXMenuItem", "AXPopUpButton", "AXLink", "AXSlider", "AXScrollBar", "AXRow", "AXCell", "AXStaticText", "AXSplitter", "AXHandle"])
    func aStrokeDoesNotBeginOnAControl(role: String) {
        #expect(verdict(Self.step(Self.drawing), ActFixture.button("Name") { $0.role = role }) == .block(.notCanvas))
    }

    @Test func aStrokeBeginsOnACanvas() {
        #expect(verdict(Self.step(Self.drawing), nil) == .allow([]))
        for role in ["AXGroup", "AXImage", "AXScrollArea", "AXLayoutArea"] {
            #expect(verdict(Self.step(Self.drawing), ActFixture.button("Drawing") { $0.role = role; $0.actions = [] }) == .allow([]), "\(role)")
        }
        #expect(verdict(Self.step(Self.drawing), ActFixture.field("") { $0.subrole = "AXSecureTextField" }) == .block(.password))
    }

    /// A file, a message or a photo would be dragged.
    @Test func aStrokeTouchesNothingInAList() {
        let item = ActFixture.button("Letter") { $0.role = "AXImage"; $0.actions = []; $0.isInCollection = true }
        #expect(verdict(Self.step(Self.drawing), item) == .block(.notCanvas))
        #expect(verdict(Self.click(), item) == .allow([]))
        func mayEnd(_ facts: ScreenGuideElementFacts?) -> Bool { ScreenGuideActPolicy.mayEndStroke(on: facts, targetPID: 42) }
        #expect(!mayEnd(item) && !mayEnd(ActFixture.button("Bold")) && !mayEnd(ActFixture.button("Trash") { $0.role = "AXImage"; $0.labels = ["Delete"] }))
        #expect(!mayEnd(ActFixture.button("Board") { $0.role = "AXGroup"; $0.pid = 43 }))
        #expect(mayEnd(nil) && mayEnd(ActFixture.button("Hello") { $0.role = "AXStaticText"; $0.actions = [] }))
    }

    private static func photo(_ change: (inout ScreenGuideElementFacts) -> Void = { _ in }) -> ScreenGuideElementFacts {
        ActFixture.button("18 June 2024") { $0.role = "AXImage"; $0.isEnabled = false; $0.isInCollection = true; change(&$0) }
    }

    /// Photos marks its whole grid as disabled.
    @Test func anItemMarkedAsDisabledCanBeClicked() {
        for role in ["AXGroup", "AXImage", "AXCell"] {
            #expect(verdict(Self.click(), Self.photo { $0.role = role }) == .allow([]), "\(role)")
            #expect(ScreenGuideActPolicy.verdict(for: .press, on: Self.photo { $0.role = role }, targetPID: 42) == .allow([]), "\(role)")
        }
        #expect(verdict(Self.step(Self.drawing), Self.photo()) == .block(.notCanvas))
        #expect(verdict(Self.click(), Self.photo { $0.labels = ["Delete"] }) == .allow([.deletes]))
        #expect(verdict(Self.click(), Self.photo { $0.labels = ["Password"] }) == .block(.password))
        #expect(verdict(Self.click(), Self.photo { $0.pid = 43 }) == .block(.otherProcess))
    }

    @Test func everythingElseMarkedAsDisabledIsLeftAlone() {
        for role in ["AXButton", "AXRow", "AXTextField", "AXMenuItem", "AXCheckBox", "AXLink", "AXStaticText"] {
            #expect(verdict(Self.click(), Self.photo { $0.role = role }) == .block(.disabled), "\(role)")
            #expect(ScreenGuideActPolicy.verdict(for: .press, on: Self.photo { $0.role = role }, targetPID: 42) == .block(.disabled), "\(role)")
        }
        #expect(verdict(Self.click(), Self.photo { $0.isInCollection = false }) == .block(.disabled))
        #expect(verdict(Self.click(), Self.photo { $0.actions = [] }) == .block(.disabled))
    }

    @Test func whatSkywalkDidNotTryIsNoRefusalOfTheApp() {
        func key(_ step: ScreenGuideStep, _ outcome: ScreenGuideStepOutcome = .failed) -> String { ScreenGuideActRecord(step: step, outcome: outcome).messageKey }
        func press(_ facts: ScreenGuideElementFacts) -> ScreenGuideStep { ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: facts) }
        let disabled = ActFixture.button("New") { $0.isEnabled = false }
        #expect(key(press(disabled)) == "Screen Guide Act Outcome Disabled")
        #expect(key(shown(Self.click(), [disabled])) == "Screen Guide Act Outcome Disabled")
        #expect(key(shown(Self.click(), [Self.photo()])) == "Screen Guide Act Outcome Not Done" && key(press(Self.photo())) == "Screen Guide Act Outcome Not Done")
        #expect(key(press(ActFixture.button("New"))) == "Screen Guide Act Outcome Failed")
        let scrolled = ScreenGuideStep(generation: 1, elementID: 1, operation: .reveal, facts: disabled)
        #expect(key(scrolled) == "Screen Guide Act Outcome Failed")
        for (step, told) in [
            (press(Self.photo()), "nothing was clicked"), (press(disabled), "the control is disabled"), (scrolled, "refused by the app"),
        ] {
            let prompt = ScreenGuideActPrompt.prompt(
                messages: ["Choose"], appName: "A", records: [ScreenGuideActRecord(step: step, outcome: .failed)], observation: observation()
            )
            #expect(prompt.contains(told), "\(told)")
        }
        #expect(key(press(disabled), .changed) == "Screen Guide Act Outcome Changed")
    }

    /// Otherwise it could only guess.
    @Test func theModelIsToldWhichStrokeIsWrong() {
        let step = shown(Self.step(.draw([[Self.place], [Self.place], [Self.place]])), [nil, ActFixture.button("Bold"), nil])
        #expect(ScreenGuideActPolicy.strokesOffCanvas(step) == [2])
        let prompt = ScreenGuideActPrompt.prompt(
            messages: ["Draw a cat"], appName: "A", records: [ScreenGuideActRecord(step: step, outcome: .notCanvas)],
            observation: observation()
        )
        #expect(prompt.contains("look at stroke 2") && !prompt.contains("Bold"))
    }

    private func observation() -> ScreenGuideObservation { ActFixture.observation([ActFixture.button("New")]) }

    // MARK: The whole step

    private func decide(_ step: ScreenGuideStep, _ pointed: [ScreenGuideElementFacts?], isRisky: Bool = false) -> ScreenGuideStepDecision {
        ScreenGuideActStepValidator.decide(step, isRisky: isRisky, pointed: pointed, targetPID: 42, bundleID: "com.example.app")
    }

    /// The same step, with what the user is shown.
    private func shown(_ step: ScreenGuideStep, _ pointed: [ScreenGuideElementFacts?]) -> ScreenGuideStep {
        var step = step
        step.pointed = pointed
        return step
    }

    @Test func theStepCarriesWhatWasFound() {
        let pencil = ActFixture.button("Pencil")
        #expect(decide(Self.click(), [pencil]) == .confirm(shown(Self.click(), [pencil]), []))
        #expect(decide(Self.click(), [nil]) == .confirm(shown(Self.click(), [nil]), [.unnamedPoint]))
        #expect(decide(Self.click(), [pencil], isRisky: true) == .confirm(shown(Self.click(), [pencil]), [.risky]))
        #expect(decide(Self.click(), [ActFixture.button("Buy")], isRisky: true) == .end(.blocked(.payment)))
    }

    @Test func everyStrokeCounts() {
        let step = Self.step(.draw([[Self.place], [Self.place], [Self.place]]))
        #expect(decide(step, [nil, nil, nil]) == .confirm(shown(step, [nil, nil, nil]), []))
        let button = ActFixture.button("Bold"), secure = ActFixture.field("") { $0.subrole = "AXSecureTextField" }
        #expect(decide(step, [nil, nil, button]) == .fail(shown(step, [nil, nil, button])))
        // The most careful one, wherever it is.
        #expect(decide(step, [nil, button, secure]) == .end(.blocked(.password)))
    }

    @Test func theUserSeesTheLiveNameAndOtherwiseTheModelsAsSuch() {
        #expect(ScreenGuideActReport.target(of: shown(Self.click("Brush"), [ActFixture.button("Delete all")])) == "Delete all")
        let label = ScreenGuideActReport.target(of: shown(Self.click("Brush"), [nil]))
        #expect(label.contains("Brush") && label != "Brush")
    }

    // MARK: Without asking

    private func runs(_ step: ScreenGuideStep, _ warnings: [ScreenGuideActWarning] = [], in bundleID: String? = "com.apple.freeform") -> Bool {
        ScreenGuideActPolicy.runsUnattended(step, warnings: warnings, bundleID: bundleID)
    }

    @Test func pointerStepsRunLikeOthersOutsideBrowsers() {
        #expect(runs(shown(Self.click(), [nil]), [.unnamedPoint]) && runs(Self.step(Self.drawing)))
        #expect(!runs(shown(Self.click(), [nil]), [.unnamedPoint, .mayRepeat]) && !runs(Self.click(), [.defaultButton]))
        for bundleID in ["com.apple.Safari", nil] {
            #expect(!runs(Self.click(), [.unnamedPoint], in: bundleID) && !runs(Self.step(Self.drawing), in: bundleID))
        }
        #expect(!runs(shown(Self.click(), [ActFixture.button("Docs") { $0.link = URL(string: "https://example.com") }])))
        #expect(!runs(shown(Self.click(), [ActFixture.button("Docs") { $0.role = "AXLink" }])))
    }
}
