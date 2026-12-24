import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// What the user says while a run goes on.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActMessageTests {
    private typealias World = ActWorld
    private typealias Sky = SkyFixture
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature

    // MARK: When it arrives

    @Test func whileTheModelThinksItIsAskedAgainWithBoth() async {
        let run = ActRun()
        await run.start()
        await run.store.send(.heard("  Add a title \n"))
        await run.asked(2)
        #expect(run.store.state.messages == ["Make a note", "Add a title"] && run.store.state.goal == "Make a note")
        #expect(run.model.cancelled.value == [1] && run.world.looks == 2)
        #expect(run.sent(2).contains("\n1. Make a note\n2. Add a title\n"))
        // The old reply is no longer wanted.
        run.model.write(lines: World.press(World.one), World.done, to: 1)
        await run.advance(.seconds(10))
        #expect(run.world.performed.isEmpty && run.end == nil)
        await run.close()
    }

    @Test func aStepUnderWayIsFinishedAndNothingElseOfItsReplyIsUsed() async {
        let run = ActRun()
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.gate.setValue(gate.stream)
        await run.start()
        run.model.write(lines: World.press(World.one), World.press(World.two), World.done)
        await run.pass(1, 0)
        await run.store.send(.heard("Add a title"))
        #expect(run.isPerforming && !run.store.state.isStopping && run.world.looks == 1)
        // On their way when the request was given up.
        await run.store.send(.proposed(1, .init(index: 1, decision: .end(.done("Ready")), reason: ""), .zero))
        await run.store.send(.replied(1, .complete(wantsPicture: false), .zero))
        #expect(run.isPerforming)
        run.world.gate.setValue(nil)
        gate.continuation.yield()
        await run.asked(2)
        #expect(run.end == nil && run.world.performed == ["1.0 One"] && run.outcomes.count == 1)
        // It was taken before the user spoke.
        #expect(run.store.state.records.first?.message == 1 && run.sent(2).contains("2. Add a title"))
        run.reply(2, World.press(World.two))
        await run.pass(2, 0)
        await run.asked(3)
        #expect(run.store.state.records.map(\.message) == [1, 2])
        await run.close()
    }

    enum Waiting: CaseIterable { case preview, confirming, handingOver }

    @Test(arguments: Waiting.allCases)
    func aStepThatWaitsIsDroppedWithoutATrace(waiting: Waiting) async {
        let run = ActRun(isUnattended: waiting != .confirming)
        await run.start()
        run.model.write(lines: World.press(waiting == .handingOver ? World.delete : World.one))
        await run.until("the step") { run.shown == ID(1) }
        await run.advance(ScreenGuideFeature.armDelay)
        await run.store.send(.heard("Add a title"))
        await run.asked(2)
        await run.store.send(.confirmTapped(ID(1)))
        await run.store.send(.continueTapped(ID(1)))
        await run.store.send(.previewEnded(ID(1)))
        await run.advance(.seconds(10))
        #expect(run.stage == .looking && run.world.performed.isEmpty && run.store.state.records.isEmpty && run.world.looks == 2)
        await run.close()
    }

    @Test func whileAnAppOpensTheRunGoesOnInItWithBoth() async {
        let run = ActRun.on(.mac())
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.appGate.setValue(gate.stream)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp("open com.apple.calculator", 1)
        await run.store.send(.heard("Then add 8"))
        #expect(run.isPerforming && run.world.looks == 1)
        gate.continuation.yield()
        await run.looked(2)
        #expect(run.store.state.context == Sky.calculator && run.outcomes == [.appOpened])
        #expect(run.store.state.records.first?.message == 1 && run.sent(2).contains("\n1. Do the sum\n2. Then add 8\n"))
        await run.close()
    }

    @Test func beforeTheStartAndAfterTheEndItIsNotForTheRun() async {
        let run = ActRun()
        await run.store.send(.heard("Add a title"))
        #expect(run.stage == .offered && run.store.state.messages == ["Make a note"])
        await run.start()
        await run.store.send(.stopTapped)
        await run.store.send(.heard("Add a title"))
        await run.expectNothingMore(.stopped)
        #expect(run.store.state.messages == ["Make a note"] && run.world.looks == 1)
    }

    /// The user has stopped, and the last step is just ending.
    @Test func whileStoppingItDoesNotBringTheRunBack() async {
        let run = ActRun()
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.gate.setValue(gate.stream)
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.pass(1, 0)
        await run.store.send(.stopTapped)
        await run.store.send(.heard("Add a title"))
        gate.continuation.yield()
        await run.ended(.stopped)
        await run.expectNothingMore(.stopped)
        #expect(run.world.looks == 1)
    }

    // MARK: What it says

    @Test func nothingSaidChangesNothing() async {
        let run = ActRun()
        await run.start()
        await run.store.send(.heard(" \n "))
        await run.settle()
        #expect(run.model.cancelled.value.isEmpty && run.world.looks == 1 && run.store.state.messages.count == 1)
        await run.close()
    }

    @Test func aVeryLongMessageIsCut() async {
        let run = ActRun()
        await run.start()
        await run.store.send(.heard(String(repeating: "z", count: 5000)))
        await run.asked(2)
        #expect(run.store.state.messages.last == String(repeating: "z", count: 1000))
        await run.close()
    }

    @Test(arguments: ["Stop", "停！", "please stop."])
    func stopEndsTheRunWithoutAModel(word: String) async {
        let run = ActRun()
        await run.start()
        run.model.write(lines: World.press(World.one))
        await run.until("the preview") { run.isPreviewing }
        await run.store.send(.heard(word))
        await run.ended(.stopped)
        await run.expectNothingMore(.stopped)
        #expect(run.model.requests.value.count == 1 && run.world.performed.isEmpty && run.store.state.messages.count == 1)
    }

    @Test(arguments: ["Stop the music", "停止播放"])
    func aTaskThatBeginsWithStopIsForTheModel(message: String) async {
        let run = ActRun()
        await run.start()
        await run.store.send(.heard(message))
        await run.asked(2)
        #expect(run.end == nil && run.store.state.messages.last == message)
        await run.close()
    }

    /// The window never changes here, which says nothing about progress while the user keeps talking.
    @Test func theFirstAndTheLatestMessagesAreSent() async {
        let run = ActRun.on(.mac(isStill: true))
        await run.start()
        for number in 1...22 {
            await run.store.send(.heard("Message \(number)."))
            await run.asked(number + 1)
        }
        #expect(run.end == nil && run.store.state.goal == "Do the sum")
        let text = run.sent(23)
        #expect(text.contains("Do the sum") && text.contains("Message 4.") && text.contains("Message 22."))
        #expect(!text.contains("Message 3.") && !text.contains("Message 1."))
        await run.close()
    }

    // MARK: Budgets

    @Test func theLimitsAreWhatWasAgreed() {
        #expect(Feature.maximumSteps == 40 && Feature.maximumLooks == 50 && Feature.workLimit == .seconds(900))
    }

    @Test func workingTimeBeginsAnew() async {
        let run = ActRun { $0.worked = Feature.workLimit - .seconds(5) }
        await run.start()
        await run.advance(.seconds(3))
        await run.store.send(.heard("Add a title"))
        await run.asked(2)
        #expect(run.store.state.worked == .zero)
        await run.advance(.seconds(20))
        #expect(run.end == nil)
        await run.close()
    }

    @Test func looksBeginAnew() async {
        let run = ActRun { $0.generation = Feature.maximumLooks - 1 }
        await run.start()
        await run.store.send(.heard("Add a title"))
        await run.asked(2)
        #expect(run.end == nil && run.store.state.generation == Feature.maximumLooks + 1)
        await run.close()
    }

    @Test func looksSinceTheMessageAreStillLimited() async {
        let run = ActRun { $0.generation = 70; $0.looksAtMessage = 71 - Feature.maximumLooks }
        await run.start()
        #expect(run.store.state.generation == 71)
        run.reply(1, World.press(World.one))
        await run.pass(71, 0)
        await run.ended(.stepLimit)
        #expect(run.world.looks == 1)
    }

    private func attempted(_ count: Int) -> [ScreenGuideActRecord] {
        (0..<count).map { index in
            ScreenGuideActRecord(step: ScreenGuideStep(
                generation: 0, index: index, elementID: 1, operation: .press, facts: ActFixture.button("Old \(index)")
            ), outcome: .changed)
        }
    }

    @Test func stepsBeginAnew() async {
        let run = ActRun { $0.records = attempted(Feature.maximumSteps - 1) }
        await run.start()
        await run.store.send(.heard("Add a title"))
        await run.asked(2)
        for generation in 2...3 {
            run.reply(generation, World.press(World.one))
            await run.pass(generation, 0)
            await run.asked(generation + 1)
        }
        #expect(run.end == nil && run.store.state.records.count == Feature.maximumSteps + 1)
        await run.close()
    }

    @Test func stepsSinceTheMessageAreStillLimited() async {
        let run = ActRun {
            $0.records = attempted(Feature.maximumSteps + 9)
            $0.budgetStart = 10
        }
        await run.start()
        run.reply(1, World.press(World.one))
        await run.pass(1, 0)
        await run.ended(.stepLimit)
        #expect(run.world.performed == ["1.0 One"])
    }
}
