import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// A click, a timer or a result that belongs to another step must do nothing. A mistake here could confirm the wrong step.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActBatchStaleTests {
    private typealias World = ActWorld
    typealias ID = ScreenGuideStep.ID
    typealias Action = ScreenGuideActFeature.Action

    /// The step in hand is 2.1. The same index in another look, the same look with another index, and both different.
    nonisolated static let current = ID(2, 1)
    nonisolated static let others = [ID(1, 1), ID(3, 1), ID(2, 0), ID(2, 2), ID(1, 0), ID(1, 2), ID(0, 1)]

    nonisolated static func actions(_ id: ID) -> [Action] {
        [
            .confirmTapped(id), .continueTapped(id), .previewEnded(id), .performed(id, .performed(.changed), .seconds(1)),
            .performed(id, .refused(.payment), .zero), .targetMoved(id), .expired(id), .armed(id), .outOfTime(id),
        ]
    }

    /// At step 2.1, which is `element`. The step before it was fine, and a third one waits.
    private func atSecondStepOfSecondLook(_ element: Int = World.two, isUnattended: Bool) async -> ActRun {
        let run = ActRun(isUnattended: isUnattended)
        run.world.results.setValue([.performed(.windowChanged), .performed(.changed)])
        func let_(_ generation: Int, _ index: Int) async {
            if isUnattended { await run.pass(generation, index) } else { await run.confirm(generation, index) }
        }
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two), World.press(World.three))
        await let_(1, 0)
        await run.asked(2)
        run.model.write(lines: World.press(World.one), World.press(element), World.press(World.three), to: 2)
        await let_(2, 0)
        await run.until("step 2.1") { run.shown == Self.current }
        return run
    }

    private func expectNothing(_ run: ActRun, after actions: [Action], sourceLocation: SourceLocation = #_sourceLocation) async {
        await run.settle()
        let state = run.store.state
        let calls = run.world.calls.value
        for action in actions {
            await run.store.send(action)
            await run.settle()
            #expect(run.store.state == state, "\(action)", sourceLocation: sourceLocation)
            #expect(run.world.calls.value == calls, "\(action)", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: others)
    func whileAStepAsks(other: ID) async {
        let run = await atSecondStepOfSecondLook(isUnattended: false)
        // Before the button is armed, nothing else may arm it.
        #expect(!run.store.state.isArmed)
        await expectNothing(run, after: [.armed(other), .armed(nil)])
        await run.armed(2, 1)
        await expectNothing(run, after: Self.actions(other))
        // The right step, but none of these belongs to a step that asks.
        await expectNothing(run, after: [
            .continueTapped(Self.current), .previewEnded(Self.current), .performed(Self.current, .performed(.changed), .zero),
            .outOfTime(Self.current),
        ])
        await run.confirm(2, 1)
        #expect(run.world.performed == ["1.0 One", "2.0 One", "2.1 Two"])
        await run.close()
    }

    @Test(arguments: others)
    func whileAStepIsShown(other: ID) async {
        let run = await atSecondStepOfSecondLook(isUnattended: true)
        #expect(run.isPreviewing)
        await expectNothing(run, after: Self.actions(other) + [.armed(nil)])
        await expectNothing(run, after: [
            .confirmTapped(Self.current), .continueTapped(Self.current), .performed(Self.current, .performed(.changed), .zero),
            .expired(Self.current), .outOfTime(Self.current),
        ])
        #expect(!run.store.state.isArmed)
        await run.pass(2, 1)
        await run.close()
    }

    @Test(arguments: others)
    func whileAStepRuns(other: ID) async {
        let run = await atSecondStepOfSecondLook(isUnattended: true)
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.gate.setValue(gate.stream)
        await run.pass(2, 1)
        #expect(run.isPerforming && run.shown == Self.current)
        await expectNothing(run, after: Self.actions(other) + [.armed(nil)])
        await expectNothing(run, after: [
            .confirmTapped(Self.current), .continueTapped(Self.current), .previewEnded(Self.current), .targetMoved(Self.current),
            .expired(Self.current),
        ])
        run.world.gate.setValue(nil)
        gate.continuation.yield()
        await run.pass(2, 2)
        #expect(run.world.performed == ["1.0 One", "2.0 One", "2.1 Two", "2.2 Three"])
        await run.close()
    }

    @Test(arguments: others)
    func whileAStepIsLeftToTheUser(other: ID) async {
        let run = await atSecondStepOfSecondLook(World.delete, isUnattended: false)
        #expect(run.isHandingOver && !run.store.state.isArmed)
        await expectNothing(run, after: [.armed(other), .armed(nil), .continueTapped(Self.current)])
        await run.armed(2, 1)
        await expectNothing(run, after: Self.actions(other))
        await expectNothing(run, after: [
            .confirmTapped(Self.current), .previewEnded(Self.current), .performed(Self.current, .performed(.changed), .zero),
            .targetMoved(Self.current), .outOfTime(Self.current),
        ])
        await run.store.send(.continueTapped(Self.current))
        await run.asked(3)
        #expect(run.store.state.records.last?.outcome == .leftToUser)
        await run.close()
    }

    /// Nothing is in hand, so nothing can be confirmed, whichever step is named.
    @Test func whileItWaitsForTheNextLine() async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.pass(1, 0)
        await run.until("waiting") { run.stage == .looking }
        await expectNothing(run, after: [ID(1, 0), ID(1, 1), ID(2, 0), ID(0, 0)].flatMap(Self.actions) + [.armed(nil)])
        await run.close()
    }

    /// What the reply to an older look says no longer fits the window.
    @Test func eventsOfAnOldLookAreIgnored() async throws {
        let run = await atSecondStepOfSecondLook(isUnattended: false)
        let step = ScreenGuideStep(generation: 1, index: 1, elementID: 2, operation: .press, facts: ActFixture.button("Two"))
        let proposal = ScreenGuideActFeature.Proposal(index: 1, decision: .confirm(step, []), reason: "Late")
        let look = ScreenGuideActFeature.Look(observation: World.look(1), unchanged: 1)
        await expectNothing(run, after: [
            .observed(1, look, .seconds(1)), .proposed(1, proposal, .seconds(1)), .replied(1, .badLine, .seconds(1)),
            .replied(1, .failed(.model(.requestFailed)), .seconds(1)), .replied(1, .complete(wantsPicture: true), .seconds(1)),
            .modelSilent(1), .proposed(3, proposal, .zero), .replied(3, .badLine, .zero), .modelSilent(3),
        ])
        await run.close()
    }

    /// While a new look is waiting for its first line, the rest of the old reply arrives.
    @Test func aLateLineOfAnOldLookIsNeverRun() async {
        let run = ActRun()
        run.world.results.setValue([.performed(.windowChanged)])
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two))
        await run.pass(1, 0)
        await run.asked(2)
        run.model.write(lines: World.press(World.three))
        run.model.finish()
        let step = ScreenGuideStep(generation: 1, index: 2, elementID: 3, operation: .press, facts: ActFixture.button("Three"))
        await run.store.send(.proposed(1, .init(index: 2, decision: .confirm(step, []), reason: ""), .zero))
        await run.store.send(.replied(1, .complete(wantsPicture: false), .zero))
        await run.advance(.seconds(10))
        #expect(run.stage == .looking && run.world.performed == ["1.0 One"] && run.world.looks == 2)
        await run.close()
    }
}
