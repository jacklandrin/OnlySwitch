import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

@MainActor
struct ScreenGuideStreamingTests {
    /// The test plays the model, piece by piece.
    private struct Model {
        let events = AsyncThrowingStream.makeStream(of: ScreenGuideModelEvent.self)
        func write(_ text: String) { events.continuation.yield(.text(text)) }
    }

    private func makeStore(
        _ model: Model, clock: TestClock<Duration>, _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<ScreenGuideFeature> {
        var state = ScreenGuideFeature.State()
        state.context = ActFixture.context
        state.question = "What is this?"
        let store = TestStore(initialState: state) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideModel.stream = { _ in model.events.stream }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { true }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.actsWithoutConfirming = { false }
            $0.screenGuideAct.isAvailable = { _ in true }
            $0.screenGuideScreen.hasAccessibility = { true }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame) }
            $0.screenGuideScreen.windowFrame = { _ in ActFixture.frame }
            configure(&$0)
        }
        store.exhaustivity = .off
        return store
    }

    /// Sends the question, then the first piece, and waits until it is shown.
    private func begin(
        _ store: TestStoreOf<ScreenGuideFeature>, _ model: Model, _ clock: TestClock<Duration>, _ piece: String
    ) async {
        await store.send(.submitTapped)
        model.write(piece)
        // The effects start in their own time.
        for _ in 0..<50 where !store.state.phase.isAnswering {
            await clock.advance(by: ScreenGuideFeature.displayInterval)
            await store.skipReceivedActions(strict: false)
        }
    }

    @Test func textIsShownWhileItArrivesAndTheParsedReplyWins() async {
        let model = Model(), clock = TestClock()
        let store = makeStore(model, clock: clock)
        await begin(store, model, clock, #"{"answer":"It is "#)
        #expect(store.state.phase == .answering("It is "))
        model.write("a no")
        model.write("te ")
        await Task.megaYield()
        #expect(store.state.phase == .answering("It is "))
        await clock.advance(by: ScreenGuideFeature.displayInterval)
        await store.receive(\.answerGrew)
        #expect(store.state.phase == .answering("It is a note "))
        // A permission reply that comes late changes nothing.
        await store.send(.retryTapped)
        #expect(store.state.phase.isAnswering)
        model.write(#""}"#)
        model.events.continuation.finish()
        await store.receive(\.resolved)
        #expect(store.state.phase == .answered("It is a note"))
        await store.finish()
    }

    @Test func anOfferCountsOnlyInACompleteReply() async {
        let model = Model(), clock = TestClock()
        let store = makeStore(model, clock: clock)
        await begin(store, model, clock, #"{"act":true,"answer":"I can do that"#)
        #expect(store.state.act == nil)
        model.events.continuation.finish()
        await store.receive(\.failed)
        #expect(store.state.phase == .incomplete("I can do that", .badReply) && store.state.act == nil && store.state.plan == nil)
        await store.send(.retryTapped)
        #expect(store.state.phase == .asking && store.state.question == "What is this?")
    }

    @Test func aFailureKeepsAllTheTextThatArrived() async {
        let model = Model(), clock = TestClock()
        let store = makeStore(model, clock: clock)
        await begin(store, model, clock, #"{"answer":"It"#)
        model.write(" is a note")
        model.events.continuation.finish(throwing: ScreenGuideFailure.requestFailed)
        await store.receive(\.failed)
        #expect(store.state.phase == .incomplete("It is a note", .requestFailed))
    }

    @Test func aReplyThatStopsTimesOut() async {
        let model = Model(), clock = TestClock()
        let store = makeStore(model, clock: clock)
        await begin(store, model, clock, #"{"answer":"It"#)
        await clock.advance(by: ScreenGuideFeature.quietLimit + ScreenGuideFeature.progressInterval)
        await store.receive(\.failed)
        #expect(store.state.phase == .incomplete("It", .timedOut))
    }

    @Test func aReplyThatNeverEndsTimesOut() async {
        let model = Model(), clock = TestClock()
        let store = makeStore(model, clock: clock)
        await begin(store, model, clock, #"{"answer":"It"#)
        for _ in 0..<20 where store.state.phase.isAnswering {
            model.write(" is")
            await Task.megaYield()
            await clock.advance(by: ScreenGuideFeature.progressInterval)
            await store.skipReceivedActions(strict: false)
        }
        guard case .incomplete(_, .timedOut) = store.state.phase else { Issue.record("Still \(store.state.phase)"); return }
    }

    @Test func aThinkingModelMayTakeLongerThanASilentOne() async {
        let model = Model(), clock = TestClock()
        let store = makeStore(model, clock: clock)
        await store.send(.submitTapped)
        for _ in 0..<12 {
            await Task.megaYield()
            model.events.continuation.yield(.working)
            await clock.advance(by: ScreenGuideFeature.progressInterval)
        }
        #expect(store.state.phase == .thinking)
        await clock.advance(by: ScreenGuideFeature.firstTextLimit + ScreenGuideFeature.progressInterval)
        await store.receive(\.failed)
        #expect(store.state.phase == .failed(.timedOut))
    }

    @Test func stoppingKeepsTheText() async {
        let model = Model(), clock = TestClock()
        let store = makeStore(model, clock: clock)
        await begin(store, model, clock, #"{"answer":"It is"#)
        await store.send(.stopAnswerTapped)
        #expect(store.state.phase == .incomplete("It is", nil))
        model.write(" a note")
        await store.finish()
        #expect(store.state.phase == .incomplete("It is", nil))
    }

    @Test func aLateReplyToAnEarlierQuestionIsIgnored() async {
        let store = makeStore(Model(), clock: TestClock()) { $0.screenGuideModel.stream = { _ in .never } }
        await store.send(.submitTapped)
        let old = store.state.request
        await store.send(.dismissTapped)
        await store.send(.invoked(ActFixture.context))
        await store.send(.binding(.set(\.question, "And this?")))
        await store.send(.submitTapped)
        #expect(store.state.request != old)
        await store.send(.answerGrew(old, "Old"))
        await store.send(.resolved(old, .init(question: "", context: ActFixture.context, destinationID: ""), .init(answer: "Old")))
        await store.send(.failed(old, .timedOut))
        await store.send(.consentMissing(old))
        #expect(store.state.phase == .thinking)
        await store.send(.dismissTapped)
    }

    /// Records what is read, and never finishes a sentence unless told to.
    private func speaking(_ spoken: LockIsolated<[String]>) -> @Sendable (String, AsyncStream<String>) async -> Void {
        { _, sentences in for await sentence in sentences { spoken.withValue { $0.append(sentence) } } }
    }

    @Test func sentencesAreReadWhileTheAnswerArrives() async {
        let model = Model(), clock = TestClock(), spoken = LockIsolated<[String]>([])
        let store = makeStore(model, clock: clock) {
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.read = speaking(spoken)
        }
        await begin(store, model, clock, #"{"answer":"It is a note. It has"#)
        while spoken.value.isEmpty { await Task.yield() }
        #expect(spoken.value == ["It is a note."])
        model.write(#" text."}"#)
        model.events.continuation.finish()
        await store.receive(\.resolved)
        await store.finish()
        #expect(spoken.value == ["It is a note.", "It has text."])
    }

    @Test func theRestOfAnOfferIsNotRead() async {
        let model = Model(), clock = TestClock(), spoken = LockIsolated<[String]>([])
        let store = makeStore(model, clock: clock) {
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.read = speaking(spoken)
        }
        await begin(store, model, clock, #"{"answer":"I can do that. You"#)
        while spoken.value.isEmpty { await Task.yield() }
        model.write(#" confirm each step.","act":true}"#)
        model.events.continuation.finish()
        await store.receive(\.resolved)
        #expect(store.state.act?.stage == .offered && spoken.value == ["I can do that."])
        await store.skipInFlightEffects(strict: false)
    }

    @Test func lockingTheMacEndsTheSpeechButNotTheAnswer() async {
        let model = Model(), clock = TestClock(), spoken = LockIsolated<[String]>([])
        let store = makeStore(model, clock: clock) {
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.read = speaking(spoken)
        }
        await begin(store, model, clock, #"{"answer":"One two. Three"#)
        while spoken.value.isEmpty { await Task.yield() }
        await store.send(.voice(.interrupted))
        model.write(#" four. Five."}"#)
        model.events.continuation.finish()
        await store.receive(\.resolved)
        await store.finish()
        #expect(store.state.phase == .answered("One two. Three four. Five.") && spoken.value == ["One two."])
    }
}

private extension ScreenGuideFeature.Phase {
    var isAnswering: Bool { if case .answering = self { true } else { false } }
}
