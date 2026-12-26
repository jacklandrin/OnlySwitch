import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// "Go on" and "try again" after a run has ended.
@MainActor
struct ScreenGuideLastRunTests {
    private typealias Run = ScreenGuideActFeature.State
    private nonisolated static let goesOn = #"{"answer":"I will go on.","act":true,"continue":true}"#
    private static let step = ScreenGuideStep(generation: 5, elementID: 1, operation: .press, facts: ActFixture.button("Pencil"))

    private static func ended(_ end: ScreenGuideActEnd = .noProgress, by destination: String? = "claude", askedBy asked: String = "claude") -> Run {
        var run = Run(context: ActFixture.context, goal: "Draw a cat")
        run.messages.append("Then a dog")
        run.generation = 5
        run.destinationID = destination
        run.askedID = asked
        run.records = [ScreenGuideActRecord(step: step, outcome: .unconfirmed, message: 2)]
        run.stage = .finished(end)
        return run
    }

    private func makeStore(
        _ run: Run, reply: String = goesOn, asking: String = "claude", acting: String = "claude",
        sent: LockIsolated<[ScreenGuideModelRequest]> = LockIsolated([]), gate: AsyncStream<Void>? = nil
    ) -> TestStoreOf<ScreenGuideFeature> {
        var state = ScreenGuideFeature.State()
        state.context = ActFixture.context
        state.phase = .answered("I can do that.")
        state.act = run
        let store = TestStore(initialState: state) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = TestClock()
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: asking, displayName: asking) }
            $0.screenGuideModel.selected = { ModelFixture.haiku }
            $0.screenGuideModel.destinationOf = { _ in ScreenGuideDestination(id: acting, displayName: acting) }
            $0.screenGuideModel.stream = answering { request in
                sent.withValue { $0.append(request) }
                if let gate { for await _ in gate { break } }
                return reply
            }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { true }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.actsWithoutConfirming = { false }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.hasAccessibility = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame) }
            $0.screenGuideScreen.windowFrame = { _ in ActFixture.frame }
            $0.screenGuideAct.isAvailable = { _ in true }
            $0.screenGuideAct.stop = { _ in }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
        }
        store.exhaustivity = .off
        return store
    }

    private func ask(_ question: String, _ store: TestStoreOf<ScreenGuideFeature>) async {
        await store.send(.askAgainTapped)
        await store.send(.binding(.set(\.question, question)))
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func goingOnTakesTheRunUp() async throws {
        let sent = LockIsolated<[ScreenGuideModelRequest]>([])
        let store = makeStore(Self.ended(), sent: sent)
        await ask("Go on", store)
        let run = try #require(store.state.act)
        #expect(run.stage == .offered && run.messages == ["Draw a cat", "Then a dog", "Go on"])
        #expect(run.earlier == ScreenGuideActEarlier(messages: 2, wasDone: false, destinationID: "claude"))
        // The old steps are known, but count neither as just taken nor against the limits.
        #expect(run.records.count == 1 && run.attempts == 0 && run.looks == 0 && run.generation == 6)
        let request = try #require(sent.value.first)
        #expect(request.systemInstructions.contains(#""continue": true"#))
        #expect(request.prompt.contains(#"{"ended":"not finished","messages":["Draw a cat","Then a dog"]}"#))
        #expect(!request.prompt.contains("Pencil"))
    }

    /// The old words may name an app to quit, whoever says "go on".
    @Test func goingOnStillAsksBeforeQuittingAfterAnOverheardMessage() async {
        var ended = Self.ended()
        ended.quitsByHand = true
        let store = makeStore(ended)
        await ask("Go on", store)
        #expect(store.state.act?.earlier != nil && store.state.act?.quitsByHand == true)
        let other = makeStore(ended, reply: #"{"answer":"Yes","act":true}"#)
        await ask("Make a note", other)
        #expect(other.state.act?.earlier == nil && other.state.act?.quitsByHand == false)
    }

    @Test func aTaskOfItsOwnStartsAnew() async {
        let store = makeStore(Self.ended(), reply: #"{"answer":"Yes","act":true}"#)
        await ask("Make a note", store)
        #expect(store.state.act?.messages == ["Make a note"] && store.state.act?.records == [] && store.state.act?.earlier == nil)
        // Declining it leaves the last run as it was.
        await store.send(.act(.declineTapped))
        #expect(store.state.lastRun?.messages.first == "Draw a cat")
    }

    /// Another provider for the steps, one for the question that saw nothing, and a run that asked nobody.
    @Test(arguments: [("claude", "openai", "claude"), ("openai", "claude", "claude"), ("claude", "claude", nil)] as [(String, String, String?)])
    func nobodyElseIsTold(asking: String, acting: String, by: String?) async {
        let sent = LockIsolated<[ScreenGuideModelRequest]>([])
        let store = makeStore(Self.ended(by: by), asking: asking, acting: acting, sent: sent)
        await ask("Go on", store)
        #expect(sent.value.count == 1 && sent.value.allSatisfy { !$0.prompt.contains("Draw a cat") && !$0.systemInstructions.contains(#""continue""#) })
        // Whatever the model says, "Go on" alone is no goal.
        #expect(store.state.act == nil)
    }

    /// One provider for questions and another for steps.
    @Test func theQuestionsProviderIsToldOnlyWhatItSaw() async {
        let sent = LockIsolated<[ScreenGuideModelRequest]>([])
        let store = makeStore(Self.ended(by: "openai"), acting: "openai", sent: sent)
        await ask("Go on", store)
        #expect(sent.value.first?.prompt.contains(#""messages":["Draw a cat"]"#) == true)
        #expect(store.state.act?.messages == ["Draw a cat", "Then a dog", "Go on"])
    }

    @Test func itEndsWithTheConversation() async {
        let new = makeStore(Self.ended())
        await new.send(.newConversationTapped)
        #expect(new.state.lastRun == nil && new.state.act == nil)
        let locked = makeStore(Self.ended())
        await locked.send(.voice(.interrupted))
        await ask("Go on", locked)
        #expect(locked.state.act == nil && locked.state.lastRun == nil)
        let closed = makeStore(Self.ended())
        await closed.send(.dismissTapped)
        #expect(closed.state.lastRun == nil)
    }

    /// A newer run that cannot be taken up must not bring back the one before it.
    @Test func onlyTheVeryLastRunCounts() async {
        let store = makeStore(Self.ended(by: nil))
        await ask("Go on", store)
        #expect(store.state.act == nil && store.state.lastRun == nil)
        let twice = makeStore(Self.ended(.done("")))
        await ask("Go on", twice)
        twice.exhaustivity = .off
        await twice.send(.act(.interrupted(.stopped)))
        #expect(twice.state.act?.earlier?.wasDone == true)
        // An offer that was not taken is no run.
        await ask("Try again", twice)
        #expect(twice.state.act?.messages == ["Draw a cat", "Then a dog", "Try again"])
    }

    // MARK: The run itself

    private func takenUp(_ world: ActWorld = ActWorld(), startApp: String? = nil) -> ActRun {
        ActRun(world, goal: "Go on") {
            $0.startApp = startApp
            if let last = ScreenGuideLastRun(Self.ended()) { $0.takeUp(last) }
        }
    }

    @Test func theRunGoesOnWithNewLimitsAndKnowsTheOldSteps() async {
        let run = takenUp()
        await run.store.send(.startTapped)
        await run.asked(1)
        #expect(run.store.state.generation == 7 && run.store.state.attempts == 0)
        // Nothing seen now says what the uncertain old step did.
        #expect(run.outcomes == [.unconfirmed])
        #expect(run.sent(1).contains("1. Draw a cat\n2. Then a dog\n3. Go on\nMessages 1 to 2 are from a task"))
        #expect(run.sent(1).contains("Pencil"))
        await run.close()
    }

    @Test func anotherProviderIsNotAskedAfterTheOffer() async {
        let world = ActWorld()
        world.actModel.setValue(ModelFixture.gemini)
        let run = takenUp(world)
        await run.store.send(.startTapped)
        await run.ended(.notAllowed)
        #expect(run.model.requests.value.isEmpty)
    }

    @Test func anAppIsOpenedFirstOnlyAfterTheUsualCheck() async {
        let world = ActWorld.mac()
        world.block.setValue(.secureInput)
        let run = takenUp(world, startApp: "Calculator")
        await run.store.send(.startTapped)
        await run.until("the preview") { run.isPreviewing }
        await run.advance(ScreenGuideActFeature.previewTime)
        await run.ended(.blocked(.secureInput))
        #expect(!run.world.calls.value.contains { $0.hasPrefix("open") })
    }

    /// The user may have picked the eraser between the runs.
    @Test func erasingAsksAgain() {
        let pencil = ActFixture.button("Pencil") { $0.role = "AXCheckBox"; $0.value = "1" }
        let records = [ScreenGuideActRecord(step: ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: pencil), outcome: .changed)]
        var eraser = ScreenGuideActEraser()
        #expect(!eraser.mayErase(after: records, messages: ["Erase the dog"], pid: 42))
        eraser.takeUp(after: records)
        #expect(eraser.mayErase(after: records, messages: ["Erase the dog"], pid: 42))
    }

    @Test func whatWasAskedBeforeTheLockIsForgotten() async {
        let gate = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(Self.ended(), reply: #"{"answer":"Yes","act":true}"#, gate: gate.stream)
        await store.send(.askAgainTapped)
        await store.send(.binding(.set(\.question, "Make a note")))
        await store.send(.submitTapped)
        await store.send(.voice(.interrupted))
        gate.continuation.yield()
        await store.receive(\.resolved)
        #expect(store.state.act?.isForgotten == true && store.state.lastRun == nil)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func theStepsModelIsToldWhatIsOld() {
        func prompt(_ earlier: ScreenGuideActEarlier?) -> String {
            ScreenGuideActPrompt.prompt(
                messages: ["Draw a cat", "Go on"], appName: "A", records: [], observation: ActFixture.observation([]), earlier: earlier
            )
        }
        #expect(prompt(ScreenGuideActEarlier(messages: 1, wasDone: true, destinationID: "claude")).contains("Message 1 is from a task that had ended as done."))
        #expect(prompt(ScreenGuideActEarlier(messages: 3, wasDone: false, destinationID: "claude")).contains("Messages 1 to 3 are from a task that had ended before"))
        #expect(!prompt(nil).contains("had ended"))
    }

    @Test func onlyTheLatestStepsAreSentAfterMany() {
        let records = (1...90).map { ScreenGuideActRecord(step: ScreenGuideStep(generation: $0, elementID: 1, operation: .press, facts: ActFixture.button("B\($0)")), outcome: .changed) }
        let prompt = ScreenGuideActPrompt.prompt(messages: ["A"], appName: "A", records: records, observation: ActFixture.observation([]))
        #expect(prompt.contains("earlier steps are left out") && !prompt.contains("\n30. ") && prompt.contains("\n31. ") && prompt.contains("\n90. "))
    }
}
