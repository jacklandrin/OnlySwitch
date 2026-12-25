import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Replies that are wrong, break off or fall silent, and runs that are stopped between two steps.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActBatchEndTests {
    private typealias World = ActWorld
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature

    // MARK: Bad lines

    /// Text, an unknown id, a control that cannot do it, an object that never ends, and nothing at all.
    nonisolated static let bad = [
        "Sure!\n", ActFixture.step(#""type":"press","element":99"#) + "\n", ActFixture.step(#""type":"choose_menu","element":1"#) + "\n",
        ActFixture.step(#""type":"press","element":1"#) + " ok\n", #"{"step":{"type":"press","element":1}"#, "", " \n",
    ]

    @Test(arguments: bad)
    func aBadFirstLineIsForgivenOnce(line: String) async {
        let run = ActRun()
        await run.start()
        run.model.write(line)
        run.model.finish()
        await run.asked(2)
        #expect(run.store.state.badReplies == 1 && run.world.performed.isEmpty)
        run.model.write(line, to: 2)
        run.model.finish(2)
        await run.ended(.badStep)
        #expect(run.model.requests.value.count == 2 && run.world.performed.isEmpty)
        await run.expectNothingMore(.badStep)
    }

    /// Nothing that follows a bad line is trusted.
    @Test func aBadLineEndsTheReplyAtOnce() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: "Sure: {}", World.press(World.one), World.press(World.two))
        await run.asked(2)
        #expect(run.model.cancelled.value == [1])
        await run.advance(.seconds(10))
        #expect(run.world.performed.isEmpty && run.stage == .looking)
        await run.close()
    }

    @Test func aBadLineAfterStepsKeepsWhatWasDone() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two), "Sure!", World.press(World.three))
        await run.pass(1, 0)
        await run.pass(1, 1)
        await run.asked(2)
        #expect(run.world.performed == ["1.0 One", "1.1 Two"] && run.store.state.badReplies == 1)
        // A good reply in between makes up for it, but only so often.
        run.model.write(lines: World.press(World.one), to: 2)
        run.model.finish(2)
        await run.pass(2, 0)
        await run.asked(3)
        for request in 3...4 {
            #expect(run.store.state.badRepliesInARow == (request == 3 ? 0 : 1))
            run.model.write(lines: "Sorry: {}", to: request)
            if request == 3 { await run.asked(4) }
        }
        await run.ended(.badStep)
        #expect(run.world.performed == ["1.0 One", "1.1 Two", "2.0 One"] && run.store.state.badReplies == 3)
        #expect(run.store.state.records.map(\.outcome) == Array(repeating: .changed, count: 3))
        await run.expectNothingMore(.badStep)
    }

    /// A click always leads to a new look, before the reply has ended.
    @Test func aGoodReplyWithAClickMakesUpForABadOne() async {
        let run = ActRun { $0.badReplies = 1; $0.badRepliesInARow = 1 }
        run.world.results.setValue([.performed(.clicked)])
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.pass(1, 0)
        await run.asked(2)
        #expect(run.store.state.badRepliesInARow == 0 && run.store.state.badReplies == 1)
        run.model.write(lines: "Sorry: {}", to: 2)
        await run.asked(3)
        await run.close()
    }

    @Test func aRunWithTooManyBadRepliesEnds() async {
        let run = ActRun { $0.badReplies = Feature.maximumBadReplies - 1 }
        await run.start()
        run.model.write(lines: "Sorry: {}")
        await run.ended(.badStep)
    }

    // MARK: Failures

    @Test func aFailureBeforeAnyLineEndsTheRun() async {
        let run = ActRun()
        await run.start()
        run.model.fail(.missingCredentials)
        await run.ended(.model(.missingCredentials))
        #expect(run.world.performed.isEmpty)
    }

    @Test func completeLinesStillRunBeforeAFailureEndsTheRun() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        // Complete to the eye, but its line never ended.
        run.model.write(World.press(World.three))
        run.model.fail(.requestFailed)
        await run.until("the first step") { run.shown == ID(1, 0) }
        await run.settle()
        #expect(run.warnings == [])
        await run.confirm(1, 0)
        await run.confirm(1, 1)
        await run.ended(.model(.requestFailed))
        #expect(run.world.performed == ["1.0 One", "1.1 Two"])
        await run.expectNothingMore(.model(.requestFailed))
    }

    // MARK: Silence

    @Test(arguments: [(Duration.zero, 120, ScreenGuideActEnd.modelTimedOut), (ScreenGuideActFeature.workLimit - .seconds(10), 10, .timeLimit)])
    func silenceBeforeTheFirstText(worked: Duration, limit: Int, end: ScreenGuideActEnd) async {
        let run = ActRun { $0.worked = worked }
        await run.start()
        // Thinking is not text.
        await run.advance(.seconds(limit / 2))
        run.model.send(.working)
        await run.advance(.seconds(limit - limit / 2) - .milliseconds(1))
        #expect(run.stage == .looking)
        await run.advance(.milliseconds(1))
        await run.ended(end)
        #expect(run.model.cancelled.value == [1])
        await run.expectNothingMore(end)
    }

    @Test func silenceAfterTheFirstText() async {
        let run = ActRun()
        await run.start()
        await run.advance(.seconds(100))
        run.model.write(lines: World.press(World.one))
        await run.settle()
        run.model.write(" ")
        await run.pass(1, 0)
        // Thinking counts now, and so does any piece of text. 1.5 seconds went by during the preview.
        await run.advance(.seconds(40))
        run.model.send(.working)
        await run.advance(.seconds(40))
        run.model.write("{")
        await run.advance(.milliseconds(44_999))
        #expect(run.stage == .looking)
        await run.advance(.milliseconds(1))
        await run.ended(.modelTimedOut)
        #expect(run.world.performed == ["1.0 One"] && run.model.cancelled.value == [1])
        await run.expectNothingMore(.modelTimedOut)
    }

    /// A model that never comes to an end.
    @Test func aReplyMayTakeFiveMinutesInAll() async {
        let run = ActRun()
        await run.start()
        for _ in 0..<7 {
            run.model.write(" ")
            await run.advance(.seconds(40))
        }
        run.model.write(" ")
        await run.advance(.milliseconds(19_999))
        #expect(run.stage == .looking)
        await run.advance(.milliseconds(1))
        await run.ended(.modelTimedOut)
        #expect(run.model.cancelled.value == [1])
    }

    /// The user is not hurried by the model, and complete lines still count.
    @Test func silenceWhileTheUserDecides() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        await run.armed(1, 0)
        await run.advance(.seconds(50))
        #expect(run.warnings == [] && run.shown == ID(1, 0) && run.end == nil)
        await run.until("the end of the request") { run.model.cancelled.value == [1] }
        await run.confirm(1, 0)
        await run.confirm(1, 1)
        await run.ended(.modelTimedOut)
        #expect(run.world.performed == ["1.0 One", "1.1 Two"])
        await run.expectNothingMore(.modelTimedOut)
    }

    // MARK: Done

    @Test(arguments: ["done", "cannot"])
    func theModelsJudgementCountsAfterCertainSteps(type: String) async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one), ActFixture.step(#""type":"\#(type)","reason":"Ready""#), World.press(World.two))
        await run.pass(1, 0)
        let end: ScreenGuideActEnd = type == "done" ? .done("Ready") : .cannot("Ready")
        await run.ended(end)
        #expect(run.world.looks == 1 && run.model.cancelled.value == [1])
        await run.expectNothingMore(end)
    }

    /// The model wrote it before it could see what the steps did.
    @Test(arguments: ["done", "cannot"], [[ScreenGuideStepOutcome.unconfirmed], [.unconfirmed, .changed], [.changed, .unconfirmed]])
    func afterAnUncertainStepItLooksAgain(type: String, outcomes: [ScreenGuideStepOutcome]) async {
        let run = ActRun()
        run.world.results.setValue(outcomes.map { .performed($0) })
        await run.start()
        for element in 1...outcomes.count { run.model.write(lines: World.press(element)) }
        run.model.write(lines: ActFixture.step(#""type":"\#(type)","reason":"Ready""#))
        for index in outcomes.indices { await run.pass(1, index) }
        await run.asked(2)
        #expect(run.end == nil && run.world.looks == 2 && run.store.state.badReplies == 0)
        // Now it has seen them.
        run.model.write(lines: World.done, to: 2)
        await run.ended(.done("Ready"))
    }

    // MARK: Stopping between two steps

    /// Where the run is when it is stopped. In each case the first step is done or under way and another could follow.
    enum Moment: CaseIterable { case waitingForALine, preview, confirming, performing }

    private func reach(_ moment: Moment) async -> (run: ActRun, release: () -> Void) {
        let run = ActRun(isUnattended: moment != .confirming)
        let gate = AsyncStream.makeStream(of: Void.self)
        if moment == .performing { run.world.gate.setValue(gate.stream) }
        await run.start()
        run.model.write(lines: World.press(World.one))
        if moment != .waitingForALine { run.model.write(lines: World.press(World.two), World.press(World.three)) }
        if moment == .confirming { await run.confirm(1, 0) } else { await run.pass(1, 0) }
        switch moment {
        case .waitingForALine: await run.until("waiting") { run.stage == .looking }
        case .preview: await run.until("the preview") { run.isPreviewing && run.shown == ID(1, 1) }
        case .confirming: await run.armed(1, 1)
        case .performing: #expect(run.isPerforming && run.shown == ID(1, 0))
        }
        return (run, { gate.continuation.yield() })
    }

    @Test(arguments: Moment.allCases, [ScreenGuideActEnd.stopped, .blocked(.leftApp)])
    func stoppingBetweenTwoStepsStartsNothingElse(moment: Moment, end: ScreenGuideActEnd) async {
        let (run, release) = await reach(moment)
        #expect(run.model.cancelled.value.isEmpty)
        await run.store.send(end == .stopped ? .stopTapped : .interrupted(end))
        // Before the call that is under way returns.
        await run.until("the end of the request") { run.model.cancelled.value == [1] }
        #expect(run.world.calls.value.contains("stop"))
        if moment == .performing {
            #expect(run.store.state.isStopping && run.end == nil)
            release()
        }
        await run.ended(end)
        #expect(run.world.performed == ["1.0 One"])
        #expect(run.store.state.records.map(\.outcome) == [.changed])
        for index in 0...1 {
            await run.store.send(.confirmTapped(ID(1, index)))
            await run.store.send(.previewEnded(ID(1, index)))
        }
        await run.expectNothingMore(end)
        #expect(run.world.performed == ["1.0 One"] && run.model.requests.value.count == 1)
    }

    @Test(arguments: Moment.allCases)
    func turningTheSettingOffBetweenTwoStepsEndsTheRun(moment: Moment) async {
        let (run, release) = await reach(moment)
        run.world.allowsAct.setValue(false)
        switch moment {
        case .waitingForALine: run.model.write(lines: World.press(World.two))
        case .preview: await run.advance(Feature.followingPreviewTime)
        case .confirming: await run.store.send(.confirmTapped(ID(1, 1)))
        case .performing: release()
        }
        await run.ended(.notAllowed)
        #expect(run.world.performed == ["1.0 One"] && run.model.cancelled.value == [1])
        await run.expectNothingMore(.notAllowed)
    }

    /// Scrolling asks nobody and is not shown first, so this is its only check.
    @Test func aScrollIsNotTakenAfterTheSettingWasTurnedOff() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.pass(1, 0)
        run.world.allowsAct.setValue(false)
        run.model.write(lines: World.scroll)
        await run.ended(.notAllowed)
        #expect(run.world.performed == ["1.0 One"])
    }

    /// A step that the app never answers. It may still happen, so nothing may follow it.
    @Test func anAppThatNeverAnswersEndsTheReplyToo() async {
        let (run, _) = await reach(.performing)
        await run.advance(Feature.performLimit)
        await run.ended(.timeLimit)
        #expect(run.store.state.records.map(\.outcome) == [.unconfirmed] && run.model.cancelled.value == [1])
        await run.expectNothingMore(.timeLimit)
    }

    @Test func aSecondStepNobodyConfirmsExpires() async {
        let (run, _) = await reach(.confirming)
        await run.advance(Feature.confirmationLimit)
        await run.ended(.expired)
        #expect(run.world.performed == ["1.0 One"] && run.model.cancelled.value == [1])
    }
}
