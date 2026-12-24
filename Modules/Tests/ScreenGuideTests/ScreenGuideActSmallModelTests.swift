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

    @Test(arguments: [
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
