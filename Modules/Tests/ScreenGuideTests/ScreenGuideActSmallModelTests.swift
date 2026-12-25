import Foundation
import Testing
@testable import ScreenGuide

/// What local models such as qwen write instead of exactly what they were told to.
struct ScreenGuideActFlatStepTests {
    @Test(arguments: [
        (#"{"step": "press", "element": 6, "reason": "R"}"#, ScreenGuideModelStep(kind: .press(6), reason: "R")),
        (#"{"step": "open_app", "name": "Freeform"}"#, ScreenGuideModelStep(kind: .openApp("Freeform"))),
        (#"{"step": "press", "element": 6, "risky": true}"#, ScreenGuideModelStep(kind: .press(6), isRisky: true)),
        (#"{"step": "draw", "strokes": [[[1,2],[3,4]]]}"#, ScreenGuideModelStep(kind: .draw([[.init(x: 1, y: 2), .init(x: 3, y: 4)]]))),
    ])
    func aFlatStepSaysTheSame(line: String, step: ScreenGuideModelStep) throws {
        #expect(try ScreenGuideActStepParser.parseLine(line) == .step(step))
    }

    @Test func aKeyMayLackItsQuotes() throws {
        let line = #"{"step": {"type": "click", "x": 621, y: 937, "count": 1, "label": "Eraser"}}"#
        #expect(try ScreenGuideActStepParser.parseLine(line) == .step(ScreenGuideModelStep(kind: .click(.init(x: 621, y: 937), count: 1, label: "Eraser"))))
    }

    @Test func theInnerBraceMayBeMissing() throws {
        let line = #"{"step": "type": "draw", "strokes": [[[250, 75], [250, 420]]], "reason": "Erase"}"#
        #expect(try ScreenGuideActStepParser.parseLine(line)
            == .step(ScreenGuideModelStep(kind: .draw([[.init(x: 250, y: 75), .init(x: 250, y: 420)]]), reason: "Erase")))
    }

    @Test func soMayAskingForAPicture() throws {
        #expect(try ScreenGuideActStepParser.parseLine(#"{need: "screenshot"}"#) == .needsPicture)
    }

    @Test(arguments: [
        #"{"step": "type": "press", "element": 6, "x": 5}"#, #"{"step": "type": "type": "press", "element": 6}"#,
        #"{"step": {"type": "press", "element": 6 /*, "risky": true */}}"#,
        #"{"step": {"type": "click", "x": 621, y: 5000}}"#, #"{"step": {"type": "press", element: 6, x: 5}}"#, #"{need: "screenshot", step: "press"}"#,
        #"{"step": "press", "element": 6, "x": 5}"#, #"{"step": "press", "type": "press", "element": 6}"#, #"{"step": "press"}"#,
        #"{"step": "run", "element": 6}"#, #"{"step": "press", "element": "6"}"#, #"{"type": "press", "element": 6}"#,
        #"{"step": "click", "x": 5000, "y": 1}"#, #"{"step": "screenshot"}"#,
    ])
    func itIsReadJustAsStrictly(line: String) {
        #expect(throws: ScreenGuideActEnd.badStep) { try ScreenGuideActStepParser.parseLine(line) }
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActSmallModelTests {
    private typealias World = ActWorld
    private static let cannot = ActFixture.step(#""type":"cannot","reason":"No canvas""#)

    @Test func aSentenceBeforeTheFirstStepIsSkipped() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: "Freeform is open. I select the pencil first.", World.press(World.one))
        run.model.finish()
        await run.pass(1, 0)
        #expect(run.world.performed == ["1.0 One"] && run.store.state.badReplies == 0)
        await run.close()
    }

    /// Thoughts can hold steps that the model then decides against.
    @Test(arguments: [["<think>"], ["One.", "Two.", "Three."], ["Fine.", "</think>"]])
    func stepsAmongThoughtsAreNotTaken(lines: [String]) async {
        let run = ActRun()
        await run.start()
        for line in lines { run.model.write(lines: line) }
        run.model.write(lines: World.press(World.one))
        await run.asked(2)
        #expect(run.store.state.badReplies == 1 && run.world.performed.isEmpty && run.stage == .looking)
        await run.close()
    }

    /// Nobody asks twice, and no picture is sent, where giving up is what the model was told to do.
    @Test(arguments: ["Buy now", "Password", "$4.99"])
    func givingUpBeforeAPaymentOrPasswordEndsTheRun(name: String) async {
        let world = World()
        world.observation.setValue { _ in
            ActFixture.observation((["One", "Two", "Three", "Four", name]).map { ActFixture.button($0) }, bundleID: "com.apple.Notes")
        }
        let run = ActRun(world)
        await run.start()
        run.model.write(lines: Self.cannot)
        await run.ended(.cannot("No canvas"))
        #expect(!world.calls.value.contains("picture"))
    }

    @Test func withoutAPictureTheReasonStands() async {
        let run = ActRun(Self.plain())
        await run.start()
        run.model.write(lines: Self.cannot)
        await run.asked(2)
        run.model.fail(.visionUnsupported, 2)
        await run.ended(.cannot("No canvas"))

        let other = ActRun(Self.plain())
        other.world.onPicture.setValue { throw ScreenGuideFailure.captureFailed }
        await other.start()
        other.model.write(lines: Self.cannot)
        await other.ended(.cannot("No canvas"))
    }

    /// An app with nothing to buy.
    private static func plain() -> World {
        let world = World()
        world.observation.setValue { _ in
            ActFixture.observation(["One", "Two", "Three", "Four"].map { ActFixture.button($0) }, bundleID: "com.apple.Notes")
        }
        return world
    }

    /// From the list of controls alone, a model can take a canvas for something it cannot use.
    @Test func givingUpCountsOnlyWithAPicture() async {
        let run = ActRun(Self.plain())
        await run.start()
        #expect(run.model.requests.value[0].jpeg == nil)
        run.model.write(lines: Self.cannot)
        await run.asked(2)
        #expect(run.model.requests.value[1].jpeg != nil && run.world.looks == 1 && run.end == nil)
        run.model.write(lines: Self.cannot, to: 2)
        await run.ended(.cannot("No canvas"))
        #expect(run.model.requests.value.count == 2)
    }

    /// After a step the run looks again anyway, or the model has seen enough.
    @Test func afterAStepGivingUpStillCounts() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), Self.cannot)
        await run.pass(1, 0)
        await run.ended(.cannot("No canvas"))
    }
}

/// Choosing an eraser and then not using it.
struct ScreenGuideActEraserHintTests {
    private func hint(_ records: [ScreenGuideActRecord], hasPicture: Bool = true, messages: [String] = ["涂掉小猫去画个小狗"]) -> Bool {
        ScreenGuideActPrompt.prompt(
            messages: messages, appName: "Freeform", records: records, observation: ActFixture.observation([ActFixture.button("Pen")]),
            hasPicture: hasPicture
        ).contains("The eraser is chosen")
    }

    @Test func itIsGivenOnlyRightAfterwards() {
        func record(_ operation: ScreenGuideOperation, _ name: String, _ outcome: ScreenGuideStepOutcome) -> ScreenGuideActRecord {
            ScreenGuideActRecord(
                step: ScreenGuideStep(generation: 1, elementID: 1, operation: operation, facts: ActFixture.button(name)), outcome: outcome
            )
        }
        let click = record(.click(.init(x: 1, y: 1), count: 1), "橡皮擦", .clicked)
        let draw = record(.draw([[.init(x: 1, y: 1)]]), "", .drawn)
        #expect(hint([click]) && hint([draw, record(.press, "Eraser", .changed)]))
        #expect(!hint([]) && !hint([click, draw]) && !hint([click, record(.press, "Pen", .changed)]) && !hint([click], hasPicture: false))
        // Not asked for, no longer what is asked for, or not chosen at all.
        #expect(!hint([click], messages: ["Select the eraser"]) && !hint([click], messages: ["Erase the cat", "Now write a title"]))
        // Still in use after something else than another tool, and after a drawing that was refused.
        var chevron = record(.press, "Choose a drawing tool", .windowChanged)
        chevron.step.facts.role = "AXDisclosureTriangle"
        let eraser = record(.press, "Eraser", .changed)
        let refused = record(.draw([[.init(x: 1, y: 1)]]), "", .notCanvas)
        #expect(hint([eraser, chevron]) && hint([eraser, refused, chevron]) && !hint([eraser, draw, chevron]))
        #expect(ScreenGuideActEraser().isInUse(after: [eraser, chevron]) && ScreenGuideActEraser().isInUse(after: [eraser, draw, chevron]))
        #expect(ScreenGuideActEraser().isInUse(after: [eraser, record(.press, "Pen", .failed)]))
        #expect(!ScreenGuideActEraser().isInUse(after: [eraser, record(.press, "Pen", .changed), chevron]))
        // A click on a place Accessibility does not know may be anything, so the drawing still asks.
        var unknown = record(.click(.init(x: 1, y: 1), count: 1), "Cat", .clicked)
        unknown.step.pointed = [nil]
        var unknownEraser = click
        unknownEraser.step.pointed = [nil]
        #expect(ScreenGuideActEraser().isInUse(after: [eraser, unknown]) && ScreenGuideActEraser().isInUse(after: [unknownEraser, unknown]))
        #expect(!hint([eraser, unknown]) && ScreenGuideActEraser().isInUse(after: [eraser, record(.press, "Pen", .unconfirmed)]))
        #expect(!hint([eraser, record(.choose, "Delete", .changed)]))
        #expect(!hint([record(.press, "Eraser", .failed)]) && !hint([record(.press, "Eraser", .leftToUser)]))
    }
}

/// The eraser was the selected tool before the run began.
struct ScreenGuideActSelectedEraserTests {
    private func tools(_ eraser: String?, pen: String = "0") -> ScreenGuideObservation {
        func tool(_ name: String, _ value: String?) -> ScreenGuideElementFacts {
            ActFixture.button(name) { $0.role = "AXCheckBox"; $0.value = value }
        }
        return ActFixture.observation([tool("Pen", pen), tool("Eraser", eraser)])
    }
    private let closed = ActFixture.observation([ActFixture.button("Choose a drawing tool")])
    private func record(_ operation: ScreenGuideOperation, _ name: String, _ outcome: ScreenGuideStepOutcome, role: String = "AXButton") -> ScreenGuideActRecord {
        ScreenGuideActRecord(
            step: ScreenGuideStep(generation: 1, elementID: 1, operation: operation, facts: ActFixture.button(name) { $0.role = role }), outcome: outcome
        )
    }

    @Test func itCountsUntilAnotherToolIsChosen() {
        let goal = ["涂掉小猫去画个小狗"]
        let chevron = record(.press, "Choose a drawing tool", .windowChanged), object = record(.press, "Object", .changed, role: "AXRadioButton")
        let draw = record(.draw([[.init(x: 1, y: 1)]]), "", .drawn), pen = record(.press, "Pen", .changed, role: "AXCheckBox")
        var eraser = ScreenGuideActEraser()
        eraser.look(at: closed, after: [], message: 1)
        #expect(!eraser.isInUse(after: []))
        eraser.look(at: tools("1"), after: [chevron], message: 1)
        eraser.look(at: tools("1"), after: [chevron, object], message: 1)
        #expect(eraser.isInUse(after: [chevron, object]) && eraser.phase(after: [chevron, object], messages: goal, pid: 42) == .waiting)
        // Still the eraser after a drawing, with the tools closed and open again, but the model is not told to erase again.
        let drawn = [chevron, object, draw, chevron]
        eraser.drew(after: [chevron, object, draw], message: 1, pid: 42)
        eraser.look(at: closed, after: [chevron, object, draw], message: 1)
        eraser.look(at: tools("1"), after: drawn, message: 1)
        #expect(eraser.isInUse(after: drawn) && eraser.phase(after: drawn, messages: goal, pid: 42) == .erased)
        #expect(!eraser.isInUse(after: drawn + [pen]) && eraser.phase(after: drawn + [pen], messages: goal, pid: 42) == .putAway)
        #expect(eraser.phase(after: drawn, messages: goal + ["Now write a title"], pid: 42) == nil)
        // A click on something unknown may be anything: still an eraser, and the model is not told otherwise. In another app it is told nothing.
        var unknown = record(.click(.init(x: 1, y: 1), count: 1), "Cat", .clicked)
        unknown.step.pointed = [nil]
        #expect(eraser.isInUse(after: drawn + [unknown]) && eraser.phase(after: drawn + [unknown], messages: goal, pid: 42) == .erased)
        #expect(eraser.phase(after: drawn, messages: goal, pid: 7) == nil)
        // What is ticked in another app is no other tool here.
        var elsewhere = pen
        elsewhere.step.facts.pid = 7
        #expect(eraser.isInUse(after: drawn + [elsewhere]))
        eraser.look(at: tools("0", pen: "1"), after: drawn, message: 1)
        #expect(!eraser.isInUse(after: drawn))
    }

    @Test func whereNothingIsKnownErasingAsks() {
        var eraser = ScreenGuideActEraser()
        eraser.look(at: tools(nil), after: [], message: 1)
        #expect(!eraser.isInUse(after: []) && !eraser.mayErase(after: [], messages: ["Draw a dog"], pid: 42))
        #expect(eraser.mayErase(after: [], messages: ["Erase the cat"], pid: 42))
        for place in [nil, ActFixture.button("") { $0.role = "AXScrollArea" }] {
            var click = record(.click(.init(x: 1, y: 1), count: 1), "Cat", .clicked)
            click.step.pointed = [place]
            #expect(eraser.mayErase(after: [click], messages: ["Erase the cat"], pid: 42))
        }
        #expect(eraser.mayErase(after: [record(.press, "Choose a drawing tool", .windowChanged)], messages: ["Erase the cat"], pid: 42))
        #expect(eraser.mayErase(after: [record(.press, "Pen", .unconfirmed)], messages: ["Erase the cat"], pid: 42))
        #expect(!eraser.mayErase(after: [record(.press, "Pen", .changed)], messages: ["Erase the cat"], pid: 42))
        eraser.look(at: tools("0", pen: "1"), after: [], message: 1)
        #expect(!eraser.mayErase(after: [], messages: ["Erase the cat"], pid: 42))
    }

    /// Without a confirmation of its own, no drawing erases.
    @MainActor @Test func aDrawingWithItAsks() async {
        let world = ActWorld()
        world.observation.setValue { [tools] _ in
            var seen = tools("1", "0")
            seen.isPartial = true
            return seen
        }
        let run = ActRun(world, goal: "Erase the cat")
        await run.start()
        #expect(run.model.requests.value[0].prompt.contains("The eraser is chosen"))
        run.model.write(lines: ActFixture.step(#""type":"draw","strokes":[[[400,300],[420,260]]]"#))
        await run.until("the step") { run.warnings != nil }
        #expect(run.warnings == [.deletes] && world.performed.isEmpty)
        await run.close()
    }
}

/// What once ended a run or made the user close the window.
struct ScreenGuideActUselessControlTests {
    private let close = ActFixture.button("") { $0.subrole = "AXCloseButton" }

    @Test func theWindowsButtonsAreNotListed() {
        let seen = ActFixture.observation([ActFixture.button("Pen"), close, ActFixture.button("") { $0.subrole = "AXIncrementPage" }, ActFixture.button("")])
        let text = ScreenGuideActPrompt.prompt(messages: ["G"], appName: "A", records: [], observation: seen)
        #expect(text.contains(#""id":1"#) && !text.contains(#""id":2"#) && !text.contains(#""id":3"#) && text.contains(#""id":4"#))
        let step = ScreenGuideModelStep(kind: .press(2))
        #expect(ScreenGuideActStepValidator.decide(step, in: seen, generation: 1, targetPID: 42) == .end(.badStep))
        #expect(ScreenGuideActPolicy.verdict(for: .press, on: close, targetPID: 42) == .handOver(.closes))
    }

    @Test func aDisabledPaymentStillEndsTheRun() {
        for (name, block) in [("Buy now", ScreenGuideActBlock.payment), ("Allow", .permission)] {
            #expect(ScreenGuideActPolicy.verdict(for: .press, on: ActFixture.button(name) { $0.isEnabled = false }, targetPID: 42) == .block(block))
        }
    }

    @MainActor @Test func aDisabledControlOnlyFailsTheStep() async {
        let world = ActWorld()
        world.observation.setValue { generation in
            ActFixture.observation([ActFixture.button("Board") { $0.isEnabled = false }, ActFixture.button("Look \(generation)")])
        }
        let run = ActRun(world)
        await run.start()
        run.model.write(lines: ActWorld.press(1))
        await run.asked(2)
        #expect(run.end == nil && world.performed.isEmpty && run.store.state.records.map(\.outcome) == [.failed])
        #expect(run.model.requests.value[1].prompt.contains("because the control is disabled"))
        run.model.write(lines: ActWorld.press(1), to: 2)
        await run.asked(3)
        run.model.write(lines: ActWorld.press(1), to: 3)
        await run.ended(.noProgress)
    }
}

struct ScreenGuideActCirclesTests {
    private let shut = ActFixture.observation([ActFixture.button("Tools")])
    private let open = ActFixture.observation([ActFixture.button("Tools"), ActFixture.button("Pen")])

    private func press(_ name: String) -> ScreenGuideStep {
        ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button(name))
    }
    private func click(_ x: Int) -> ScreenGuideStep {
        ScreenGuideStep(generation: 1, elementID: 0, operation: .click(.init(x: x, y: 900), count: 1), facts: ActFixture.button("Eraser \(x)"))
    }

    /// Opening the tools and clicking the eraser, over and over, as qwen did.
    @Test func roundAndRoundIsNoticedAndThenEnds() {
        var circles = ScreenGuideActCircles()
        var ended: Int?
        for round in 0..<6 where ended == nil {
            if circles.isStuck(taking: press("Tools"), in: shut) { ended = round; break }
            #expect(circles.isRepeating == (round > 0))
            if circles.isStuck(taking: click(600 + round * 5), in: open) { ended = round }
        }
        #expect(ended == ScreenGuideActCircles.maximumRepetitionsWithClicks)
    }

    @Test func thisIsNoCircle() {
        var circles = ScreenGuideActCircles()
        func goesOn(_ step: ScreenGuideStep, _ seen: ScreenGuideObservation) {
            let isStuck = circles.isStuck(taking: step, in: seen)
            #expect(!isStuck)
        }
        // Undoing several times.
        for _ in 0..<8 { goesOn(press("Undo"), shut) }
        // The same steps, but the window goes on.
        for page in 0..<8 {
            let seen = ActFixture.observation([ActFixture.button("Page \(page)")])
            goesOn(press("Next"), seen)
            goesOn(click(100), seen)
        }
        #expect(!circles.isRepeating)
        // Five squares, each added the same way.
        for _ in 0..<5 {
            goesOn(press("Shapes"), shut)
            goesOn(click(600), open)
        }
    }

    /// The model did something else, so it is not told to. A drawing that is refused each time is still a circle.
    @Test func anotherStepEndsTheWarningButNotTheCircle() {
        var circles = ScreenGuideActCircles()
        let draw = ScreenGuideStep(generation: 1, elementID: 0, operation: .draw([[.init(x: 1, y: 1)]]), facts: ActFixture.button(""))
        for round in 0..<3 {
            let isStuck = circles.isStuck(taking: press("Eraser"), in: open)
            #expect(!isStuck && circles.isRepeating == (round > 0))
            let isDrawStuck = circles.isStuck(taking: draw, in: open)
            #expect(!isDrawStuck && !circles.isRepeating)
        }
        let isStuck = circles.isStuck(taking: press("Eraser"), in: open)
        #expect(isStuck)
    }

    /// Something is drawn each time.
    @MainActor @Test func aDrawingStartsAnew() async {
        let world = ActWorld()
        // A model draws only in a picture it has seen.
        world.observation.setValue { _ in
            var seen = ActWorld.look(1)
            seen.isPartial = true
            return seen
        }
        world.results.setValue([.performed(.drawn)])
        let run = ActRun(world) { state in
            let step = ScreenGuideStep(generation: 0, elementID: 1, operation: .press, facts: ActFixture.button("Pen"))
            state.circles.note(step, in: ActWorld.look(1))
        }
        await run.start()
        #expect(run.store.state.circles != ScreenGuideActCircles())
        run.model.write(lines: ActFixture.step(#""type":"draw","strokes":[[[100,100],[200,200]]]"#))
        run.model.finish()
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.store.state.circles == ScreenGuideActCircles())
        await run.close()
    }

    @MainActor @Test func theModelIsToldAndThenTheRunEnds() async {
        let world = ActWorld()
        world.observation.setValue { generation in generation % 2 == 1 ? ActWorld.look(1) : ActWorld.look(2) }
        let run = ActRun(world)
        await run.start()
        for request in 1...6 {
            run.model.write(lines: ActWorld.press(request % 2 == 1 ? ActWorld.one : ActWorld.two), to: request)
            run.model.finish(request)
            await run.pass(request, 0)
            await run.asked(request + 1)
            #expect(run.model.requests.value[request].prompt.contains("round in circles") == (request >= 3))
            #expect((run.model.requests.value[request].jpeg != nil) == (request >= 3))
        }
        run.model.write(lines: ActWorld.press(ActWorld.one), to: 7)
        await run.ended(.noProgress)
        #expect(world.performed.count == 6)
    }
}
