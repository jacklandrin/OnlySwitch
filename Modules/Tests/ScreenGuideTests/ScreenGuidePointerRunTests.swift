import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Clicking and drawing in a run.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuidePointerRunTests {
    private typealias World = ActWorld
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature
    private nonisolated static let draw = ActFixture.step(#""type":"draw","strokes":[[[400,300],[420,260]]],"reason":"R""#)
    private nonisolated static func click(_ label: String) -> String {
        ActFixture.step(#""type":"click","x":500,"y":500,"count":1,"label":"\#(label)","reason":"R""#)
    }

    /// The first look sends a picture. The later ones would not need one by themselves.
    private func seeing(_ bundleID: String? = "com.apple.Notes", _ results: [ScreenGuideStepResult] = [.performed(.drawn)]) -> ActWorld {
        let world = ActWorld()
        world.results.setValue(results)
        world.observation.setValue { generation in
            var seen = ActWorld.look(generation, bundleID: bundleID)
            seen.isPartial = generation == 1
            return seen
        }
        return world
    }

    /// The model chose places in a picture it never saw.
    @Test(arguments: [draw, click("Pencil")])
    func withoutAPictureOneIsTakenFirst(line: String) async {
        let run = ActRun()
        await run.start()
        #expect(run.model.requests.value.first?.jpeg == nil)
        run.model.write(lines: line)
        await run.asked(2)
        #expect(run.model.requests.value.last?.jpeg == Data([1]))
        #expect(run.store.state.badReplies == 0 && run.world.performed.isEmpty && !run.world.calls.value.contains("point 1.0"))
        await run.close()
    }

    @Test func aClickIsJudgedByWhatIsThere() async {
        let run = ActRun(seeing())
        run.world.results.setValue([.performed(.clicked)])
        run.world.onPoint.setValue { _ in [ActFixture.button("Brush")] }
        await run.start()
        run.reply(1, Self.click("Pencil"))
        await run.until("the preview") { run.isPreviewing }
        #expect(run.world.calls.value.contains("point 1.0"))
        #expect(run.store.state.step?.pointed == [ActFixture.button("Brush")])
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.outcomes == [.clicked])
        // The result was not checked, so the model has to see it.
        #expect(run.model.requests.value.last?.jpeg != nil)
        await run.close()
    }

    @Test func whenStepsAskAPlaceWithoutANameIsMarked() async {
        let run = ActRun(seeing(), isUnattended: false)
        await run.start()
        run.reply(1, Self.click("Pencil"))
        await run.until("the step") { run.warnings != nil }
        #expect(run.warnings == [.unnamedPoint])
        await run.close()
    }

    @Test func inABrowserEachAsks() async {
        for line in [Self.draw, Self.click("Pencil")] {
            let run = ActRun(seeing("com.apple.Safari"))
            await run.start()
            run.reply(1, line)
            await run.until("the step") { run.warnings != nil }
            #expect(run.world.performed.isEmpty)
            await run.close()
        }
    }

    @Test func aRiskyPlaceIsLeftToTheUserOrEndsTheRun() async {
        let handed = ActRun(seeing())
        await handed.start()
        handed.reply(1, Self.click("Empty Trash"))
        await handed.until("the hand-over") { handed.isHandingOver }
        #expect(handed.world.performed.isEmpty)
        await handed.close()

        let blocked = ActRun(seeing())
        blocked.world.onPoint.setValue { _ in [ActFixture.button("Buy now")] }
        await blocked.start()
        blocked.reply(1, Self.click("Pencil"))
        await blocked.ended(.blocked(.payment))
        #expect(blocked.world.performed.isEmpty)
    }

    @Test func whatCannotBeReadIsNotClicked() async {
        let run = ActRun(seeing())
        run.world.onPoint.setValue { _ in throw ScreenGuideActEnd.blocked(.leftApp) }
        await run.start()
        run.reply(1, Self.click("Pencil"))
        await run.ended(.blocked(.leftApp))
        #expect(run.world.performed.isEmpty)
    }

    // MARK: Several in one reply

    @Test func drawingsFollowEachOther() async {
        let run = ActRun(seeing())
        await run.start()
        run.reply(1, Self.draw, Self.draw, Self.draw)
        for index in 0...2 { await run.pass(1, index) }
        await run.asked(2)
        #expect(run.world.performed.count == 3 && run.world.looks == 2 && run.outcomes == [.drawn, .drawn, .drawn])
        #expect(run.model.requests.value.last?.jpeg != nil)
        await run.close()
    }

    @Test(arguments: [
        [click("Pencil"), draw], [draw, click("Pencil")], [click("A"), click("B")], [draw, ActWorld.press(1)],
    ])
    func nothingElseFollowsWithoutANewLook(lines: [String]) async {
        let isClick = lines[0].contains("click")
        let run = ActRun(seeing("com.apple.Notes", [.performed(isClick ? .clicked : .drawn)]))
        await run.start()
        run.model.write(lines.map { $0 + "\n" }.joined())
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.world.performed.count == 1 && run.store.state.badReplies == 0)
        await run.close()
    }

    @Test func aDrawingWaitsForANewLookAfterAnotherStep() async {
        let run = ActRun(seeing("com.apple.Notes", [.performed(.textMatches)]))
        await run.start()
        run.model.write(lines: World.type, Self.draw)
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.world.performed == ["1.0 Title"] && run.store.state.badReplies == 0)
        await run.close()
    }

    @Test func aDrawingUnderWayGoesOnWhileTheUserSpeaksAndTheNextWaits() async {
        let run = ActRun(seeing())
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.gate.setValue(gate.stream)
        await run.start()
        run.reply(1, Self.draw, Self.draw)
        await run.pass(1, 0)
        await run.store.send(.holding(true))
        #expect(run.isPerforming && !run.store.state.isStopping)
        run.world.gate.setValue(nil)
        gate.continuation.yield()
        await run.until("the first drawing") { run.outcomes == [.drawn] }
        await run.advance(.seconds(10))
        #expect(run.world.performed.count == 1)
        await run.store.send(.holding(false))
        await run.pass(1, 1)
        await run.close()
    }

    // MARK: Results

    @Test func aPlaceThatIsNoCanvasIsAFailedStep() async {
        let before = ActRun(seeing())
        before.world.onPoint.setValue { _ in [ActFixture.button("Bold")] }
        await before.start()
        before.reply(1, Self.draw)
        await before.asked(2)
        #expect(before.outcomes == [.notCanvas] && before.world.performed.isEmpty && before.end == nil)
        await before.close()

        // It came there after the preview had begun.
        let after = ActRun(seeing("com.apple.Notes", [.refused(.notCanvas)]))
        await after.start()
        after.reply(1, Self.draw)
        await after.pass(1, 0)
        await after.asked(2)
        #expect(after.outcomes == [.notCanvas] && after.end == nil)
        await after.close()
    }

    /// The window stays as it is each time, which says nothing about a drawing.
    @Test func theFourthDrawingThatCannotBeginEndsTheRun() async {
        let run = ActRun(seeing())
        run.world.onPoint.setValue { _ in [ActFixture.button("Bold")] }
        await run.start()
        for request in 1...4 {
            #expect(run.end == nil)
            await run.asked(request)
            run.reply(request, ActFixture.step(#""type":"draw","strokes":[[[\#(request),300],[420,260]]]"#))
        }
        await run.ended(.noProgress)
        #expect(run.outcomes == [.notCanvas, .notCanvas, .notCanvas] && run.world.performed.isEmpty)
    }

    @Test func theSameClickAgainAndAgainEndsTheRun() async {
        let run = ActRun(seeing("com.apple.Notes", [.performed(.clicked)]))
        await run.start()
        for request in 1...3 {
            await run.asked(request)
            run.reply(request, Self.click("Pencil"))
            await run.pass(request, 0)
        }
        await run.asked(4)
        run.reply(4, Self.click("Pencil"))
        await run.ended(.noProgress)
        #expect(run.world.performed.count == 3)
    }

    /// The app refuses the press each time, and the engine clicks instead.
    @Test func theSamePressThatIsClickedAgainAndAgainEndsTheRun() async {
        let run = ActRun(seeing("com.apple.Notes", [.performed(.clicked)]))
        await run.start()
        for request in 1...3 {
            await run.asked(request)
            run.reply(request, ActWorld.press(1))
            await run.pass(request, 0)
        }
        await run.asked(4)
        run.reply(4, ActWorld.press(1))
        await run.ended(.noProgress)
        #expect(run.world.performed.count == 3 && run.outcomes == [.clicked, .clicked, .clicked])
    }

    /// It said so before it could see the drawing.
    @Test func doneAfterADrawingIsNotBelieved() async {
        let run = ActRun(seeing())
        await run.start()
        run.reply(1, Self.draw, World.done)
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.end == nil && run.model.requests.value.last?.jpeg != nil)
        run.reply(2, World.done)
        await run.ended(.done("Ready"))
    }

    /// Where the controls once said too little, asking each time would double every look.
    @Test func anAppThatNeededTwoPicturesKeepsGettingThem() async {
        let run = ActRun()
        await run.start()
        for look in 1...2 {
            run.model.write(lines: World.need, to: 2 * look - 1)
            await run.asked(2 * look)
            run.reply(2 * look, World.press(1))
            await run.pass(look, 0)
            await run.asked(2 * look + 1)
        }
        #expect(run.model.requests.value.map { $0.jpeg != nil } == [false, true, false, true, true])
        await run.close()
    }

    @Test func movingTheMouseEndsTheRun() async {
        let run = ActRun(seeing("com.apple.Notes", [.userTookOver]))
        await run.start()
        run.model.write(lines: Self.draw, Self.draw)
        await run.pass(1, 0)
        await run.ended(.userTookOver)
        // Some of it may be on the canvas.
        #expect(run.outcomes == [.unconfirmed])
        await run.expectNothingMore(.userTookOver)
    }

    @Test func drawingMayTakeTwoMinutes() async {
        let run = ActRun(seeing())
        run.world.gate.setValue(AsyncStream { _ in })
        await run.start()
        run.reply(1, Self.draw)
        await run.pass(1, 0)
        await run.advance(.seconds(120) - .milliseconds(1))
        #expect(run.isPerforming)
        await run.advance(.milliseconds(1))
        await run.ended(.timeLimit)
        #expect(run.outcomes == [.unconfirmed])
    }

    /// A drawing needs room, and only a run asks for that much.
    @Test func aRunMayWriteMore() async {
        let run = ActRun()
        await run.start()
        #expect(run.model.requests.value.first?.maximumOutputTokens == 16384)
        #expect(ScreenGuideModelRequest(systemInstructions: "", prompt: "", jpeg: nil).maximumOutputTokens == 4096)
        await run.close()
    }
}
