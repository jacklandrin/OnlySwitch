import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// When the rest of a reply no longer fits, it is dropped, its request ends, and the window is looked at again.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActBatchDropTests {
    private typealias World = ActWorld
    private typealias ID = ScreenGuideStep.ID

    /// The first step has this result while two more wait and the reply goes on.
    private func afterFirst(_ line: String, _ result: ScreenGuideStepResult) async -> ActRun {
        let run = ActRun()
        run.world.results.setValue([result])
        await run.start()
        run.model.write(lines: line, World.press(World.two), World.press(World.three))
        // Scrolling runs without a preview.
        if line != World.scroll { await run.pass(1, 0) }
        return run
    }

    private func expectNewLook(_ run: ActRun, sourceLocation: SourceLocation = #_sourceLocation) async {
        await run.asked(2, sourceLocation: sourceLocation)
        #expect(run.model.cancelled.value == [1], sourceLocation: sourceLocation)
        // The old reply goes on, and time passes.
        run.model.write(lines: World.press(World.three))
        await run.advance(.seconds(5))
        #expect(run.stage == .looking && run.world.performed.count == 1 && run.world.looks == 2, sourceLocation: sourceLocation)
        await run.close()
    }

    @Test(arguments: [ScreenGuideStepOutcome.windowChanged, .gone, .failed])
    func aPressThatChangedMoreThanItsButton(outcome: ScreenGuideStepOutcome) async {
        let run = await afterFirst(World.press(World.one), .performed(outcome))
        #expect(run.store.state.records.map(\.outcome) == [outcome])
        await expectNewLook(run)
    }

    /// Slow apps may do it later, whatever was seen so far.
    @Test(arguments: [ScreenGuideStepOutcome.unconfirmed, .changed, .windowChanged])
    func aCallThatWasNotAnswered(outcome: ScreenGuideStepOutcome) async {
        let run = await afterFirst(World.press(World.one), .unanswered(outcome))
        await run.asked(2)
        #expect(run.store.state.records.map(\.wasAnswered) == [false])
        await expectNewLook(run)
    }

    @Test(arguments: [World.choose, World.press(World.title), World.type])
    func anUncertainStepThatShouldHaveBeenSeen(line: String) async {
        await expectNewLook(await afterFirst(line, .performed(.unconfirmed)))
    }

    /// Everything has moved.
    @Test(arguments: [ScreenGuideStepOutcome.scrolled, .unconfirmed])
    func scrolling(outcome: ScreenGuideStepOutcome) async {
        await expectNewLook(await afterFirst(World.scroll, .performed(outcome)))
    }

    @Test func aStepThatNoLongerFits() async {
        let run = await afterFirst(World.press(World.one), .stale)
        #expect(run.store.state.records.isEmpty)
        await expectNewLook(run)
    }

    @Test(arguments: [
        (World.press(World.one), ScreenGuideStepOutcome.changed), (World.press(World.one), .unconfirmed),
        (World.press(World.title), .focused), (World.type, .textMatches),
    ])
    func otherwiseTheNextStepFollows(line: String, outcome: ScreenGuideStepOutcome) async {
        let run = await afterFirst(line, .performed(outcome))
        await run.pass(1, 1)
        #expect(run.world.performed.count == 2 && run.world.looks == 1 && run.model.cancelled.value.isEmpty)
        #expect(run.store.state.records.first?.outcome == outcome)
        await run.close()
    }

    /// The new note may not be there yet, so the text would go into the old one.
    @Test(arguments: [World.type, World.press(World.title), World.choose, World.scroll], [ScreenGuideStepOutcome.unconfirmed, .changed])
    func onlyAButtonFollowsAPress(next: String, outcome: ScreenGuideStepOutcome) async {
        let run = ActRun()
        run.world.results.setValue([.performed(outcome)])
        await run.start()
        run.model.write(lines: World.press(World.one), next, World.press(World.two))
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.world.performed == ["1.0 One"] && run.model.cancelled.value == [1])
        await run.close()
    }

    /// Something was found right before acting that only the user may do.
    @Test func aHandOverRightBeforeActing() async {
        let run = await afterFirst(World.press(World.one), .handOver(.deletes))
        await run.until("the hand-over") { run.isHandingOver }
        #expect(run.shown == ID(1, 0))
        await run.until("the end of the request") { run.model.cancelled.value == [1] }
        await run.armed(1, 0)
        await run.advance(.seconds(10))
        #expect(run.world.looks == 1)
        await run.store.send(.continueTapped(ID(1, 0)))
        await expectNewLook(run)
        #expect(run.store.state.records.map(\.outcome) == [.leftToUser])
    }

    @Test(arguments: [
        (ScreenGuideStepResult.refused(.leftApp), ScreenGuideActEnd.blocked(.leftApp)),
        (.refused(.secureInput), .blocked(.secureInput)), (.skipped, .stopped),
    ])
    func aRefusalEndsTheRun(result: ScreenGuideStepResult, end: ScreenGuideActEnd) async {
        let run = await afterFirst(World.press(World.one), result)
        await run.ended(end)
        #expect(run.model.cancelled.value == [1] && run.world.performed.count == 1)
        await run.expectNothingMore(end)
    }

    // MARK: Decisions in the middle

    @Test func aHandOverInTheMiddle() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.empty), World.press(World.two))
        await run.pass(1, 0)
        await run.until("the hand-over") { run.isHandingOver && run.shown == ID(1, 1) }
        // Nothing planned after it can still fit, so the reply ends here.
        await run.until("the end of the request") { run.model.cancelled.value == [1] }
        await run.armed(1, 1)
        await run.store.send(.confirmTapped(ID(1, 1)))
        await run.store.send(.continueTapped(ID(1, 1)))
        await run.asked(2)
        #expect(run.world.performed == ["1.0 One"])
        #expect(run.store.state.records.map(\.outcome) == [.changed, .leftToUser])
        await run.close()
    }

    @Test func aRiskyStepInTheMiddleIsConfirmed() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), ActFixture.step(#""type":"press","element":2,"risky":true"#))
        await run.pass(1, 0)
        await run.until("the question") { run.warnings == [.risky] && run.shown == ID(1, 1) }
        await run.advance(.seconds(10))
        #expect(run.world.performed == ["1.0 One"])
        await run.close()
    }

    @Test func aBlockedStepInTheMiddleEndsTheRun() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.buy), World.press(World.two))
        await run.pass(1, 0)
        await run.ended(.blocked(.payment))
        #expect(run.world.performed == ["1.0 One"] && run.model.cancelled.value == [1])
        #expect(run.store.state.records.map(\.outcome) == [.changed])
        await run.expectNothingMore(.blocked(.payment))
    }

    /// One look is good for one attempt per control. "55" on a calculator takes two looks.
    @Test(arguments: [ScreenGuideStepOutcome.changed, .unconfirmed])
    func theSameControlTwice(outcome: ScreenGuideStepOutcome) async {
        let run = ActRun()
        run.world.results.setValue([.performed(outcome)])
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two), World.press(World.one), World.press(World.three))
        await run.pass(1, 0)
        await run.pass(1, 1)
        await run.asked(2)
        #expect(run.world.performed == ["1.0 One", "1.1 Two"] && run.model.cancelled.value == [1])
        // The window changed, so it is no repetition.
        run.model.write(lines: World.press(World.one), to: 2)
        await run.pass(2, 0)
        #expect(run.world.performed.last == "2.0 One")
        await run.close()
    }

    /// Also with another operation: its value or caret is no longer what was seen.
    @Test func theSameFieldForAnotherOperation() async {
        let run = ActRun()
        run.world.results.setValue([.performed(.focused)])
        await run.start()
        run.model.write(lines: World.press(World.title), World.type, World.press(World.two))
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.world.performed == ["1.0 Title"] && run.end == nil)
        await run.close()
    }

    // MARK: Afterwards

    /// The new look shows what the presses did, before the model is told about them.
    @Test func uncertainPressesAreSettledByTheNextLook() async {
        let run = ActRun()
        run.world.results.setValue([.performed(.unconfirmed)])
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        run.model.finish()
        await run.pass(1, 0)
        await run.pass(1, 1)
        await run.asked(2)
        #expect(run.model.requests.value.last?.prompt.contains("uncertain") == false)
        await run.until("the settled records") { run.store.state.records.map(\.outcome) == [.windowChanged, .windowChanged] }
        await run.close()
    }

    @Test func anUnansweredPressStaysUncertainAfterOthers() async {
        let run = ActRun()
        run.world.results.setValue([.performed(.unconfirmed), .unanswered(.unconfirmed)])
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        run.model.finish()
        await run.pass(1, 0)
        await run.pass(1, 1)
        await run.asked(2)
        #expect(run.model.requests.value.last?.prompt.contains(#"2. press {"label":"Two"}: uncertain"#) == true)
        await run.settle()
        #expect(run.store.state.records.map(\.outcome) == [.unconfirmed, .unconfirmed])
        // So the same step asks, although steps run by themselves.
        run.model.write(lines: World.press(World.two), to: 2)
        await run.until("the repeated step") { run.shown == ID(2, 0) }
        #expect(run.warnings == [.mayRepeat])
        await run.close()
    }

    @Test func twoRepliesWithoutAnyEffectEndTheRun() async {
        let run = ActRun()
        run.world.observation.setValue { _ in World.look(0) }
        run.world.results.setValue([.performed(.unconfirmed)])
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        run.model.finish()
        await run.pass(1, 0)
        await run.pass(1, 1)
        await run.asked(2)
        // The last step again, and nothing had changed.
        run.model.write(lines: World.press(World.two), to: 2)
        await run.ended(.noProgress)
        #expect(run.world.performed.count == 2)
    }
}
