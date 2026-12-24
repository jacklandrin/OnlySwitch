import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Several steps in one reply, run while it arrives. Every step keeps all of its checks.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActBatchTests {
    private typealias World = ActWorld
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature

    // MARK: Running while the reply arrives

    @Test func theFirstStepRunsBeforeTheReplyHasEnded() async {
        let run = ActRun()
        await run.start()
        #expect(run.stage == .looking)
        // Complete to the eye, but rubbish could still follow on the same line.
        run.model.write(World.press(World.one))
        await run.settle()
        #expect(run.stage == .looking && run.store.state.records.isEmpty)
        run.model.write("\n")
        await run.pass(1, 0)
        await run.until("waiting for the next line") { run.stage == .looking }
        #expect(run.world.performed == ["1.0 One"] && run.world.looks == 1)
        #expect(run.model.cancelled.value.isEmpty)

        run.model.write(lines: World.press(World.two))
        await run.pass(1, 1)
        #expect(run.world.performed == ["1.0 One", "1.1 Two"] && run.world.looks == 1 && run.model.requests.value.count == 1)
        await run.close()
        #expect(run.model.cancelled.value == [1])
    }

    @Test func stepsRunInOrderAndThenItLooksAgain() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.type, World.press(World.three), World.press(World.one))
        run.model.finish()
        for index in 0..<3 { await run.pass(1, index) }
        await run.asked(2)
        #expect(run.world.calls.value == [
            "observe 1", "ask", "perform 1.0 Title", "perform 1.1 Three", "perform 1.2 One", "observe 2", "ask",
        ])
        #expect(run.store.state.records.map(\.id) == [ID(1, 0), ID(1, 1), ID(1, 2)])
        run.model.write(lines: World.done, to: 2)
        await run.ended(.done("Ready"))
    }

    /// The last line of a reply needs no line break.
    @Test func theLastLineCountsWhenTheReplyEnds() async {
        let run = ActRun()
        await run.start()
        run.model.write(World.press(World.one) + "\n" + World.press(World.two))
        run.model.finish()
        await run.pass(1, 0)
        await run.pass(1, 1)
        #expect(run.world.performed == ["1.0 One", "1.1 Two"])
        await run.close()
    }

    @Test func aReplyWithoutPiecesIsReadWhenItIsComplete() async {
        let run = ActRun()
        await run.start()
        run.model.send(.working)
        run.model.send(.completed(World.press(World.one) + "\n" + World.press(World.two)))
        run.model.finish()
        await run.pass(1, 0)
        await run.pass(1, 1)
        #expect(run.world.performed == ["1.0 One", "1.1 Two"])
        await run.close()
    }

    /// Otherwise every step would be proposed twice.
    @Test func theWholeTextAtTheEndIsNotReadAgain() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        run.model.send(.completed(World.press(World.one) + "\n"))
        run.model.finish()
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.world.performed == ["1.0 One"] && run.store.state.badReplies == 0)
        await run.close()
    }

    // MARK: Confirming

    @Test func everyStepIsConfirmedByItself() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        run.model.finish()
        await run.confirm(1, 0)
        await run.until("the second step") { run.shown == ID(1, 1) }
        // An earlier click, once more, and one that is too early.
        #expect(run.warnings == [] && !run.store.state.isArmed)
        await run.store.send(.confirmTapped(ID(1, 0)))
        await run.store.send(.confirmTapped(ID(1, 1)))
        await run.advance(.seconds(10))
        #expect(run.world.performed == ["1.0 One"] && run.warnings == [])
        await run.confirm(1, 1)
        #expect(run.world.performed == ["1.0 One", "1.1 Two"])
        await run.close()
    }

    /// The model's words belong to the step they were written for.
    @Test func theReasonIsThatOfTheStepShown() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        await run.armed(1, 0)
        #expect(run.store.state.reason == "R1")
        await run.confirm(1, 0)
        await run.armed(1, 1)
        #expect(run.store.state.reason == "R2")
        await run.close()
    }

    // MARK: By itself

    @Test func theFirstStepOfARunIsShownLongerThanTheOthers() async {
        #expect(Feature.previewTime == .milliseconds(1500) && Feature.followingPreviewTime == .milliseconds(400))
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two), World.press(World.three))
        run.model.finish()
        for (index, time) in [1500, 400, 400].enumerated() {
            await run.until("preview \(index)") { run.isPreviewing && run.shown == ID(1, index) }
            #expect(run.store.state.highlight == ActFixture.button("One").frame)
            await run.advance(.milliseconds(time - 1))
            #expect(run.isPreviewing && run.world.performed.count == index)
            await run.advance(.milliseconds(1))
            await run.until("step \(index)") { run.world.performed.count == index + 1 }
        }
        // Also after a new look.
        await run.asked(2)
        run.model.write(lines: World.press(World.one), to: 2)
        await run.until("preview") { run.isPreviewing }
        await run.advance(.milliseconds(399))
        #expect(run.isPreviewing && run.world.performed.count == 3)
        await run.advance(.milliseconds(1))
        await run.until("the step") { run.world.performed.last == "2.0 One" }
        await run.close()
    }

    @Test(arguments: [0, 1])
    func aWindowThatMovesDuringThePreviewDropsTheRest(index: Int) async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two), World.press(World.three))
        if index == 1 { await run.pass(1, 0) }
        await run.until("preview") { run.isPreviewing && run.shown == ID(1, index) }
        run.world.windowFrame.setValue(ActFixture.frame.offsetBy(dx: 50, dy: 0))
        await run.advance(index == 0 ? .milliseconds(500) : .milliseconds(400))
        await run.asked(2)
        #expect(run.world.performed.count == index && run.model.cancelled.value == [1])
        await run.close()
    }

    @Test func aWindowThatMovesWhileASecondStepAsksDropsTheRest() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two), World.press(World.three))
        await run.confirm(1, 0)
        await run.armed(1, 1)
        run.world.windowFrame.setValue(ActFixture.frame.offsetBy(dx: 50, dy: 0))
        await run.advance(Feature.watchInterval)
        await run.asked(2)
        await run.store.send(.confirmTapped(ID(1, 1)))
        #expect(run.world.performed == ["1.0 One"] && run.model.cancelled.value == [1])
        await run.close()
    }

    @Test(arguments: [(World.ok, [ScreenGuideActWarning.defaultButton]), (World.link, [])])
    func aLaterStepWithAWarningOrALinkIsStillConfirmed(element: Int, warnings: [ScreenGuideActWarning]) async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(element))
        run.model.finish()
        await run.pass(1, 0)
        await run.until("the second step") { run.shown == ID(1, 1) }
        #expect(run.warnings == warnings)
        await run.advance(.seconds(10))
        #expect(run.world.performed == ["1.0 One"] && run.warnings == warnings)
        await run.confirm(1, 1)
        await run.close()
    }

    @Test(arguments: ["com.apple.Safari", nil])
    func inABrowserEveryStepIsConfirmed(bundleID: String?) async {
        let run = ActRun()
        run.world.observation.setValue { World.look($0, bundleID: bundleID) }
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        run.model.finish()
        for index in 0...1 {
            await run.until("step \(index)") { run.shown == ID(1, index) }
            #expect(run.warnings == [])
            await run.advance(.seconds(10))
            #expect(run.world.performed.count == index)
            await run.confirm(1, index)
        }
        await run.close()
    }

    @Test(arguments: ["setting", "VoiceOver"])
    func turningItOffBetweenStepsAsksForTheNextOne(reason: String) async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.pass(1, 0)
        if reason == "VoiceOver" { run.world.isVoiceOverOn.setValue(true) } else { run.world.skipsConfirming.setValue(false) }
        run.model.write(lines: World.press(World.two))
        await run.until("the second step") { run.shown == ID(1, 1) }
        #expect(run.warnings == [])
        await run.advance(.seconds(10))
        #expect(run.world.performed == ["1.0 One"])
        await run.confirm(1, 1)
        await run.close()
    }

    /// Turned off while the second step was shown: that step asks after all, and the first one is not meant.
    @Test func turningItOffDuringASecondPreviewAsksForThatStep() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        await run.pass(1, 0)
        await run.until("preview") { run.isPreviewing && run.shown == ID(1, 1) }
        run.world.skipsConfirming.setValue(false)
        await run.advance(Feature.followingPreviewTime)
        #expect(run.warnings == [] && run.shown == ID(1, 1) && !run.store.state.isArmed)
        #expect(run.world.performed == ["1.0 One"])
        await run.confirm(1, 1)
        await run.close()
    }

    @Test func aLaterStepThatMayRepeatIsConfirmed() async {
        let run = ActRun { state in
            state.records = [ScreenGuideActRecord(
                step: ScreenGuideStep(generation: -1, elementID: 3, operation: .press, facts: ActFixture.button("Two")), outcome: .unconfirmed
            )]
        }
        await run.start()
        // The uncertain step makes the look ask for a picture, which changes nothing here.
        run.model.write(lines: World.press(World.one), World.press(World.two))
        await run.pass(1, 0)
        await run.until("the second step") { run.shown == ID(1, 1) }
        #expect(run.warnings == [.mayRepeat])
        await run.close()
    }

    // MARK: Limits

    @Test func aLongerReplyIsCutAfterFiveSteps() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(1), World.press(2), World.press(3), World.press(4), World.press(5), World.press(6), World.press(7))
        for index in 0..<5 { await run.pass(1, index) }
        await run.asked(2)
        #expect(run.world.performed == ["1.0 One", "1.1 Two", "1.2 Three", "1.3 Four", "1.4 Five"])
        #expect(run.model.cancelled.value == [1] && run.store.state.badReplies == 0)
        await run.close()
    }

    /// What follows the fifth step is not even read, so it cannot be a bad line.
    @Test func theRequestEndsWithTheFifthStep() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        run.model.write(lines: World.press(1), World.press(2), World.press(3), World.press(4), World.press(5), "Sorry!")
        await run.until("the end of the request") { run.model.cancelled.value == [1] }
        #expect(run.shown == ID(1, 0) && run.world.performed.isEmpty)
        await run.close()
        #expect(run.store.state.badReplies == 0)
    }

    private func attempted(_ count: Int) -> [ScreenGuideActRecord] {
        (0..<count).map { index in
            ScreenGuideActRecord(step: ScreenGuideStep(
                generation: 0, index: index, elementID: 1, operation: .press, facts: ActFixture.button("Old")
            ), outcome: .changed)
        }
    }

    @Test(arguments: [true, false])
    func noStepIsTakenBeyondTheLimitInTheMiddleOfAReply(isUnattended: Bool) async {
        let run = ActRun(isUnattended: isUnattended) { $0.records = attempted(Feature.maximumSteps - 2) }
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two), World.press(World.three))
        for index in 0...1 {
            if isUnattended { await run.pass(1, index) } else { await run.confirm(1, index) }
        }
        await run.ended(.stepLimit)
        #expect(run.store.state.attempts == Feature.maximumSteps && run.model.cancelled.value == [1])
        #expect(run.world.performed == ["1.0 One", "1.1 Two"])
        await run.expectNothingMore(.stepLimit)
    }

    @Test func theWorkingTimeIsCheckedBeforeEveryStep() async {
        let run = ActRun { $0.worked = Feature.workLimit - .seconds(10) }
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.gate.setValue(gate.stream)
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        await run.pass(1, 0)
        await run.advance(.seconds(12))
        gate.continuation.yield()
        await run.ended(.timeLimit)
        #expect(run.world.performed == ["1.0 One"] && run.store.state.records.map(\.outcome) == [.changed])
        await run.expectNothingMore(.timeLimit)
    }

    @Test func onlyWaitingForTheModelIsWorkingTime() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        await run.advance(.seconds(30))
        run.model.write(lines: World.press(World.one))
        await run.until("the first step") { run.shown == ID(1, 0) }
        #expect(run.store.state.worked == .seconds(30))
        // The user takes their time while the next line arrives.
        await run.advance(.seconds(20))
        run.model.write(lines: World.press(World.two))
        await run.advance(.seconds(20))
        #expect(run.store.state.worked == .seconds(30))
        await run.confirm(1, 0)
        await run.confirm(1, 1)
        await run.until("waiting") { run.stage == .looking }
        #expect(run.store.state.worked == .seconds(30))
        await run.advance(.seconds(7))
        run.model.write(lines: World.press(World.three))
        await run.until("the third step") { run.shown == ID(1, 2) }
        #expect(run.store.state.worked == .seconds(37))
        await run.close()
    }

    /// The last allowed look may still run its steps, but no other look begins.
    @Test func looksAreLimitedToo() async {
        let run = ActRun { $0.generation = Feature.maximumLooks - 1 }
        await run.start()
        run.model.write(lines: World.press(World.one))
        run.model.finish()
        await run.pass(Feature.maximumLooks, 0)
        await run.ended(.stepLimit)
        #expect(run.world.looks == 1)
    }
}
