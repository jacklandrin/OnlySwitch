import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// While the user speaks or types, no new step starts.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActHoldingTests {
    private typealias World = ActWorld
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature

    @Test func aStepThatArrivesWaits() async {
        let run = ActRun()
        await run.start()
        await run.store.send(.holding(true))
        #expect(run.store.state.isHolding)
        run.model.write(lines: World.press(World.one))
        await run.advance(.seconds(20))
        #expect(run.world.performed.isEmpty && run.isRunning)
        await run.store.send(.holding(false))
        #expect(!run.store.state.isHolding)
        await run.pass(1, 0)
        #expect(run.world.performed == ["1.0 One"])
        await run.close()
    }

    /// Scrolling is neither confirmed nor shown first.
    @Test func scrollingWaitsToo() async {
        let run = ActRun()
        await run.start()
        await run.store.send(.holding(true))
        run.model.write(lines: World.scroll)
        await run.advance(.seconds(5))
        #expect(run.world.performed.isEmpty)
        await run.store.send(.holding(false))
        await run.until("the scroll") { run.world.performed == ["1.0 List"] }
        await run.close()
    }

    @Test func aPreviewBeginsAgainAfterwards() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.until("the preview") { run.isPreviewing }
        await run.advance(.seconds(1))
        await run.store.send(.holding(true))
        await run.advance(.seconds(20))
        #expect(run.world.performed.isEmpty && run.isRunning)
        await run.store.send(.holding(false))
        await run.until("the preview again") { run.isPreviewing && run.shown == ID(1) }
        await run.advance(Feature.previewTime - .milliseconds(1))
        #expect(run.world.performed.isEmpty)
        await run.advance(.milliseconds(1))
        await run.until("the step") { run.world.performed == ["1.0 One"] }
        await run.close()
    }

    /// The last tick of the preview and the talk key can come together.
    @Test func aPreviewThatHasJustEndedStartsNothing() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.until("the preview") { run.isPreviewing }
        await run.store.send(.holding(true))
        await run.store.send(.previewEnded(ID(1)))
        await run.settle()
        #expect(run.world.performed.isEmpty)
        await run.close()
    }

    @Test func confirmingWaitsUntilTheUserHasFinished() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.armed(1, 0)
        await run.store.send(.holding(true))
        await run.store.send(.confirmTapped(ID(1)))
        await run.settle()
        #expect(run.world.performed.isEmpty)
        await run.store.send(.holding(false))
        await run.confirm(1, 0)
        #expect(run.world.performed == ["1.0 One"])
        await run.close()
    }

    @Test func aStepUnderWayEndsNormallyAndTheNextWaits() async {
        let run = ActRun()
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.gate.setValue(gate.stream)
        await run.start()
        run.model.write(lines: World.type, World.press(World.one))
        await run.pass(1, 0)
        await run.store.send(.holding(true))
        #expect(run.isPerforming && !run.store.state.isStopping)
        run.world.gate.setValue(nil)
        gate.continuation.yield()
        await run.until("its result") { run.outcomes == [.changed] }
        await run.advance(.seconds(10))
        #expect(run.world.performed == ["1.0 Title"] && run.isRunning)
        await run.store.send(.holding(false))
        await run.pass(1, 1)
        #expect(run.world.performed == ["1.0 Title", "1.1 One"])
        await run.close()
    }

    @Test func lookingGoesOn() async {
        let run = ActRun()
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.gate.setValue(gate.stream)
        run.world.results.setValue([.performed(.windowChanged)])
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.pass(1, 0)
        await run.store.send(.holding(true))
        #expect(run.store.state.isHolding)
        gate.continuation.yield()
        await run.asked(2)
        #expect(run.store.state.isHolding && run.world.looks == 2)
        await run.close()
    }

    /// A lost key-up must not hold the run for ever.
    @Test func itEndsByItselfAfterAMinute() async {
        let run = ActRun(isUnattended: false)
        await run.start()
        await run.store.send(.holding(true))
        await run.advance(Feature.holdingLimit - .milliseconds(1))
        #expect(run.store.state.isHolding)
        run.model.write(lines: World.press(World.one))
        await run.advance(.milliseconds(1))
        #expect(!run.store.state.isHolding)
        await run.confirm(1, 0)
        await run.close()
    }

    @Test func everyTimeHasItsOwnMinute() async {
        let run = ActRun()
        await run.start()
        await run.store.send(.holding(true))
        await run.advance(.seconds(50))
        await run.store.send(.holding(false))
        await run.store.send(.holding(true))
        await run.advance(.seconds(50))
        #expect(run.store.state.isHolding && run.isRunning)
        await run.close()
    }

    @Test func itIsNoWorkingTime() async {
        let run = ActRun()
        await run.start()
        await run.advance(.seconds(3))
        await run.store.send(.holding(true))
        run.model.write(lines: World.press(World.one))
        await run.advance(.seconds(30))
        await run.store.send(.holding(false))
        await run.pass(1, 0)
        #expect(run.store.state.worked == .seconds(3))
        await run.close()
    }

    @Test func stoppingStillWorks() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.until("the preview") { run.isPreviewing }
        await run.store.send(.holding(true))
        #expect(run.store.state.isHolding)
        await run.store.send(.stopTapped)
        #expect(run.end == .stopped && !run.store.state.isHolding)
        await run.store.send(.holding(false))
        await run.expectNothingMore(.stopped)
    }

    @Test func thereIsNothingToHoldBeforeTheStartOrAfterTheEnd() async {
        let run = ActRun()
        await run.store.send(.holding(true))
        #expect(!run.store.state.isHolding)
        await run.start()
        await run.store.send(.stopTapped)
        await run.store.send(.holding(true))
        #expect(!run.store.state.isHolding && run.end == .stopped)
    }
}
