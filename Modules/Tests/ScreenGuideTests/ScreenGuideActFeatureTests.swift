import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

@MainActor
struct ScreenGuideActFeatureTests {
    private typealias Feature = ScreenGuideActFeature
    private typealias ID = ScreenGuideStep.ID
    private nonisolated static let run = UUID(0)
    private nonisolated static let press = ActFixture.step(#""type":"press","element":1,"reason":"R""#)
    private nonisolated static let done = ActFixture.step(#""type":"done","reason":"Ready""#)

    /// Plays back observations and replies, and records every call.
    private final class World: Sendable {
        let observations: LockIsolated<[ScreenGuideObservation]>
        let replies: LockIsolated<[String]>
        let result = LockIsolated(ScreenGuideStepResult.performed(.unconfirmed))
        let calls = LockIsolated<[String]>([])
        let prompts = LockIsolated<[String]>([])
        let isAllowed = LockIsolated(true)
        let windowFrame = LockIsolated<CGRect?>(ActFixture.frame)

        init(_ observations: [[ScreenGuideElementFacts]], _ replies: [String]) {
            self.observations = LockIsolated(observations.map { ActFixture.observation($0) })
            self.replies = LockIsolated(replies)
        }
        func log(_ call: String) { calls.withValue { $0.append(call) } }
        /// The last item repeats.
        static func next<Item: Sendable>(_ items: LockIsolated<[Item]>) -> Item {
            items.withValue { $0.count > 1 ? $0.removeFirst() : $0[0] }
        }
    }

    private func makeStore(
        _ world: World, clock: TestClock<Duration> = TestClock(), _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<Feature> {
        var state = Feature.State(context: ActFixture.context, goal: "Make a note")
        state.isArmed = true
        let store = TestStore(initialState: state) { Feature() } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .incrementing
            $0.screenGuideAct.observe = { run, generation, _ in
                world.log("observe \(generation)")
                #expect(run == Self.run)
                return World.next(world.observations)
            }
            $0.screenGuideAct.perform = { _, step in
                world.log("perform \(step.id.generation).\(step.id.index) \(step.operation)")
                return world.result.value
            }
            $0.screenGuideAct.stop = { _ in world.log("stop") }
            $0.screenGuideModel.selected = { ModelFixture.haiku }
            $0.screenGuideModel.destinationOf = ModelFixture.destination
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideAct.picture = { _, _, _ in Data([1]) }
            $0.screenGuideModel.stream = answering { request in
                world.prompts.withValue { $0.append(request.prompt) }
                return World.next(world.replies)
            }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.allowsAct = { world.isAllowed.value }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuideScreen.windowFrame = { _ in world.windowFrame.value }
            configure(&$0)
        }
        store.exhaustivity = .off
        return store
    }

    private func isConfirming(_ store: TestStoreOf<Feature>) -> Bool {
        if case .confirming = store.state.stage { true } else { false }
    }

    @Test func looksProposesWaitsActsAndLooksAgain() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")], [ActFixture.button("New"), ActFixture.field("Title")]], [Self.press, Self.done])
        let store = makeStore(world, clock: clock)
        await store.send(.startTapped) { $0.stage = .looking; $0.generation = 1 }
        await store.receive(\.proposed)
        #expect(isConfirming(store) && store.state.reason == "R" && store.state.highlight == ActFixture.button("New").frame)
        #expect(world.calls.value == ["observe 1"])

        // Too early, and for a step that is not shown.
        await store.send(.confirmTapped(ID(1)))
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.confirmTapped(ID(0)))
        await store.send(.confirmTapped(ID(2)))
        await store.send(.startTapped)
        #expect(world.calls.value == ["observe 1"])

        await store.send(.confirmTapped(ID(1)))
        await store.receive(\.performed)
        await store.receive(\.proposed)
        #expect(store.state.stage == .finished(.done("Ready")))
        // The button did not change, but the window did.
        #expect(store.state.records.map(\.outcome) == [.windowChanged])
        #expect(world.calls.value == ["observe 1", "perform 1.0 press", "observe 2", "stop"])
        #expect(world.prompts.value.allSatisfy { $0.contains("\n1. Make a note\n") })
        #expect(world.prompts.value.count == 2 && world.prompts.value.last?.contains(#"1. press {"label":"New"}"#) == true)
    }

    @Test func scrollingNeedsNoConfirmationAfterTheStart() async {
        let list = ActFixture.button("List") { $0.actions = ["AXScrollToVisible"] }
        let world = World([[list], [list, list]], [ActFixture.step(#""type":"scroll","element":1"#), Self.done])
        let store = makeStore(world)
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await store.receive(\.performed)
        await store.receive(\.proposed)
        #expect(world.calls.value == ["observe 1", "perform 1.0 reveal", "observe 2", "stop"])
    }

    @Test func aFinalDeletionIsNeverPerformedForTheUser() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("Empty Trash")], []], [Self.press, Self.done])
        let store = makeStore(world, clock: clock)
        await store.send(.startTapped)
        await store.receive(\.proposed)
        #expect(store.state.stage == .handingOver(
            ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("Empty Trash")), .deletes
        ))
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.confirmTapped(ID(1)))
        await store.send(.continueTapped(ID(1)))
        await store.receive(\.proposed)
        #expect(store.state.records.map(\.outcome) == [.leftToUser])
        #expect(world.calls.value == ["observe 1", "observe 2", "stop"])
    }

    @Test func aStepThatNoLongerFitsIsLookedAtAgainAndNotRepeated() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        world.result.setValue(.stale)
        let store = makeStore(world, clock: clock)
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.confirmTapped(ID(1)))
        await store.receive(\.performed)
        await store.receive(\.proposed)
        // Nothing was done, so the same step may be proposed; it needs a new confirmation.
        #expect(isConfirming(store) && store.state.generation == 2 && !store.state.isArmed && store.state.records.isEmpty)
        await store.send(.confirmTapped(ID(1)))
        #expect(world.calls.value == ["observe 1", "perform 1.0 press", "observe 2"])
        await store.send(.stopTapped)
    }

    @Test func theSameStepWithoutAnyEffectEndsTheRun() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = makeStore(world, clock: clock)
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.confirmTapped(ID(1)))
        await store.receive(\.performed)
        await store.receive(\.proposed)
        #expect(store.state.stage == .finished(.noProgress))
        #expect(store.state.records.map(\.outcome) == [.unconfirmed])
    }

    @Test func twoLooksWithoutAChangeEndTheRun() async {
        let clock = TestClock()
        let world = World(
            [[ActFixture.button("A"), ActFixture.button("B")]], [Self.press, ActFixture.step(#""type":"press","element":2"#)]
        )
        let store = makeStore(world, clock: clock)
        await store.send(.startTapped)
        for generation in 1...2 {
            await store.receive(\.proposed)
            await clock.advance(by: ScreenGuideFeature.armDelay)
            await store.receive(\.armed)
            await store.send(.confirmTapped(ID(generation)))
            await store.receive(\.performed)
        }
        await store.receive(.replied(3, .failed(.noProgress), .zero))
        #expect(store.state.stage == .finished(.noProgress))
        #expect(world.prompts.value.count == 2)
    }

    /// Like entering "55" in a calculator.
    @Test func theSameStepIsFineWhenTheWindowChanged() async {
        let clock = TestClock()
        let five = ActFixture.button("5")
        let world = World([[five], [five, ActFixture.button("Display 5")], [five, ActFixture.button("Display 55")]], [Self.press, Self.press, Self.done])
        let store = makeStore(world, clock: clock)
        await store.send(.startTapped)
        for generation in 1...2 {
            await store.receive(\.proposed)
            await clock.advance(by: ScreenGuideFeature.armDelay)
            await store.receive(\.armed)
            await store.send(.confirmTapped(ID(generation)))
            await store.receive(\.performed)
        }
        await store.receive(\.proposed)
        #expect(store.state.stage == .finished(.done("Ready")))
        #expect(store.state.records.map(\.outcome) == [.windowChanged, .windowChanged])
    }

    @Test func stepsAreLimited() async {
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = makeStore(world)
        let step = ScreenGuideStep(generation: 100, elementID: 1, operation: .press, facts: ActFixture.button("New"))
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await store.send(.stopTapped)
        var state = store.state
        state.run = Self.run
        state.stage = .performing(step)
        state.generation = 100
        state.looksAtMessage = 99
        state.records = (0..<(Feature.maximumSteps - 1)).map { index in
            var step = step
            step.generation = index
            return ScreenGuideActRecord(step: step, outcome: .changed)
        }
        #expect(state.attempts == Feature.maximumSteps - 1)
        let last = TestStore(initialState: state) { Feature() } withDependencies: {
            $0.screenGuideAct.stop = { _ in }
            $0.screenGuidePreferences.speaksReplies = { false }
        }
        last.exhaustivity = .off
        await last.send(.performed(ID(100), .performed(.changed), .zero))
        #expect(last.state.stage == .finished(.stepLimit) && last.state.records.count == Feature.maximumSteps)
    }

    @Test func waitingForTheUserIsNotWorkingTime() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = makeStore(world, clock: clock) {
            $0.screenGuideModel.stream = answering { _ in try await clock.sleep(for: .seconds(30)); return Self.press }
        }
        await store.send(.startTapped)
        await clock.advance(by: .seconds(30))
        await store.receive(\.proposed)
        #expect(store.state.worked == .seconds(30))
        await clock.advance(by: .seconds(40))
        #expect(store.state.worked == .seconds(30))
        await clock.advance(by: .seconds(21))
        await store.receive(\.expired)
        #expect(store.state.stage == .finished(.expired))
    }

    @Test func aSlowModelOrASpentBudgetEndsTheRun() async {
        for (worked, end) in [(Duration.zero, ScreenGuideActEnd.modelTimedOut), (Feature.workLimit - .seconds(10), .timeLimit)] {
            let clock = TestClock()
            var state = Feature.State(context: ActFixture.context, goal: "G")
            state.isArmed = true
            state.worked = worked
            let store = TestStore(initialState: state) { Feature() } withDependencies: {
                $0.continuousClock = clock
                $0.uuid = .incrementing
                $0.screenGuidePreferences.allowsAct = { true }
                $0.screenGuidePreferences.allowsAppControl = { false }
                $0.screenGuidePreferences.actModel = { nil }
                $0.screenGuidePreferences.speaksReplies = { false }
                $0.screenGuideAct.stop = { _ in }
                $0.screenGuideModel.selected = { nil }
                $0.screenGuideAct.observe = { _, _, _ in try await Task.never() }
            }
            store.exhaustivity = .off
            await store.send(.startTapped)
            await clock.advance(by: min(Feature.lookLimit, Feature.workLimit - worked))
            await store.receive(\.modelSilent)
            #expect(store.state.stage == .finished(end))
        }
    }

    @Test func aWindowThatMovesMakesTheStepOutOfDate() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = makeStore(world, clock: clock)
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        world.windowFrame.setValue(ActFixture.frame.offsetBy(dx: 50, dy: 0))
        await clock.advance(by: Feature.watchInterval)
        await store.receive(\.targetMoved)
        #expect(store.state.stage == .looking)
        await store.receive(\.proposed)
        await store.send(.confirmTapped(ID(1)))
        #expect(!world.calls.value.contains { $0.hasPrefix("perform") })
        await store.send(.stopTapped)
    }

    @Test func stoppingDuringAStepLetsItEndAndStartsNothingElse() async {
        let clock = TestClock()
        let gate = AsyncStream.makeStream(of: Void.self)
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = makeStore(world, clock: clock) {
            $0.screenGuideAct.perform = { _, _ in
                world.log("perform")
                for await _ in gate.stream { break }
                return .performed(.changed)
            }
        }
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.confirmTapped(ID(1)))
        // A double click confirms once.
        await store.send(.confirmTapped(ID(1)))
        for _ in 0..<500 where !world.calls.value.contains("perform") { try? await Task.sleep(for: .milliseconds(2)) }
        await store.send(.interrupted(.blocked(.leftApp)))
        #expect(store.state.isStopping && world.calls.value.contains("stop"))
        await store.send(.stopTapped)
        gate.continuation.yield()
        await store.receive(\.performed)
        #expect(store.state.stage == .finished(.blocked(.leftApp)))
        #expect(store.state.records.map(\.outcome) == [.changed])
        #expect(world.calls.value == ["observe 1", "perform", "stop", "stop"])
    }

    @Test func anAppThatNeverAnswersIsReportedAsUncertain() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = makeStore(world, clock: clock) {
            $0.screenGuideAct.perform = { _, _ in try? await Task.never(); return .skipped }
        }
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.confirmTapped(ID(1)))
        await clock.advance(by: Feature.performLimit)
        await store.receive(\.outOfTime)
        #expect(store.state.stage == .finished(.timeLimit))
        #expect(store.state.records.map(\.outcome) == [.unconfirmed])
    }

    @Test func blocksAndBadRepliesEndTheRun() async {
        // A bad reply is forgiven once. It never leads to a step.
        for (reply, end, requests) in [
            ("I pressed it.", ScreenGuideActEnd.badStep, 2), (ActFixture.step(#""type":"press","element":9"#), .badStep, 2),
            (ActFixture.step(#""type":"press","element":2"#), .blocked(.payment), 1),
            (ActFixture.step(#""type":"cannot","reason":"No"#+#"""#), .cannot("No"), 1),
        ] {
            let world = World([[ActFixture.button("New"), ActFixture.button("Buy")]], [reply])
            let store = makeStore(world)
            await store.send(.startTapped)
            for _ in 0..<500 where store.state.isRunning {
                await store.skipReceivedActions(strict: false)
                try? await Task.sleep(for: .milliseconds(2))
            }
            #expect(store.state.stage == .finished(end))
            #expect(world.prompts.value.count == requests)
            #expect(!world.calls.value.contains { $0.hasPrefix("perform") })
        }
    }

    @Test func theSettingAndTheConsentAreCheckedAgain() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = makeStore(world, clock: clock)
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        world.isAllowed.setValue(false)
        await store.send(.confirmTapped(ID(1)))
        #expect(store.state.stage == .finished(.notAllowed))

        let other = makeStore(World([[]], [Self.done])) {
            $0.screenGuidePreferences.hasConsent = { _ in false }
            $0.screenGuideModel.stream = answering { _ in Issue.record("Must not be sent"); return "" }
        }
        await other.send(.startTapped)
        await other.receive(.replied(1, .failed(.notAllowed), .zero))
        #expect(other.state.stage == .finished(.notAllowed))
    }

    @Test func onlyTheSummaryIsSpoken() async {
        let spoken = LockIsolated<[String]>([])
        let store = makeStore(World([[]], [Self.done])) {
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.speak = { text in spoken.withValue { $0.append(text) } }
        }
        await store.send(.startTapped)
        await store.receive(\.proposed)
        await store.finish()
        #expect(spoken.value.count == 1 && spoken.value[0].contains("Ready"))
    }
}
