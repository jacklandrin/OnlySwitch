import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// How an ordinary question leads to a lesson, and what a lesson keeps out.
@MainActor
struct ScreenGuideTeachOfferTests {
    private func makeStore(
        clock: TestClock<Duration> = TestClock(), teach: ScreenGuideTeachFeature.State? = nil, reply: String = #"{"answer":"In two steps.","teach":true}"#,
        _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<ScreenGuideFeature> {
        var state = ScreenGuideFeature.State()
        state.context = ActFixture.context
        state.question = " How do I make a note? "
        state.teach = teach
        if teach != nil { state.phase = .answered("In two steps.") }
        let store = TestStore(initialState: state) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideModel.stream = answering { _ in reply }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAct = { true }
            $0.screenGuideAct.isAvailable = { _ in true }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.hasAccessibility = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.elements = { _ in [] }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame) }
            $0.screenGuideScreen.windowFrame = { _ in ActFixture.frame }
            $0.screenGuideTeach.surroundings = { TeachFixture.surroundings(secret: true) }
            configure(&$0)
        }
        store.exhaustivity = .off
        return store
    }

    private func running() -> ScreenGuideTeachFeature.State {
        var state = ScreenGuideTeachFeature.State(goal: "How do I make a note?")
        state.stage = .paused(.secret)
        return state
    }

    @Test func theOfferQuotesTheUserAndWaitsForStart() async {
        let clock = TestClock()
        let store = makeStore(clock: clock)
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        #expect(store.state.teach?.goal == "How do I make a note?" && store.state.act == nil)
        await store.receive(\.teach.appeared)
        await store.send(.submitTapped)
        await store.send(.teach(.startTapped))
        #expect(store.state.teach?.stage == .offered)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.teach.armed)
        await store.send(.teach(.startTapped))
        #expect(store.state.isBusy)
        await store.receive(\.teach.looked)
        #expect(store.state.teach?.stage == .paused(.secret))
        await store.skipInFlightEffects(strict: false)
    }

    @Test func aLessonWinsOverARunAndSwitchChangesOverBoth() async {
        let both = makeStore(reply: #"{"answer":"A","act":true,"teach":true}"#)
        await both.send(.submitTapped)
        await both.receive(\.resolved)
        #expect(both.state.act == nil && both.state.teach?.stage == .offered)
        await both.skipInFlightEffects(strict: false)
        let plan = makeStore(reply: #"{"answer":"A","teach":true,"actions":[{"id":"darkMode","on":true}]}"#) {
            $0.screenGuidePreferences.allowsSwitchControl = { true }
            $0.screenGuideSwitches.offered = { [ScreenGuideSwitch(id: "darkMode", modelName: "Dark Mode", title: "Dark Mode")] }
        }
        await plan.send(.submitTapped)
        await plan.receive(\.resolved)
        #expect(plan.state.plan != nil && plan.state.teach == nil)
        await plan.skipInFlightEffects(strict: false)
    }

    @Test func nothingElseStartsDuringALesson() async {
        let store = makeStore(teach: running())
        let before = store.state
        for action in [ScreenGuideFeature.Action.askAgainTapped, .newConversationTapped, .submitTapped, .voice(.pressed(ActFixture.context))] {
            await store.send(action)
        }
        #expect(store.state == before)
    }

    @Test func theFirstDismissalStopsTheSecondCloses() async {
        let store = makeStore(teach: running())
        await store.send(.dismissTapped)
        await store.receive(\.teach.stopTapped)
        #expect(store.state.teach?.stage == .finished(.stopped))
        await store.send(.dismissTapped)
        #expect(store.state == ScreenGuideFeature.State())
    }

    @Test func lockingTheMacStopsALesson() async {
        let store = makeStore(teach: running())
        await store.send(.voice(.interrupted))
        await store.receive(\.teach.stopTapped)
        #expect(store.state.teach?.stage == .finished(.stopped))
    }

    @Test func decliningAndTheNextQuestionRemoveTheOffer() async {
        for action in [ScreenGuideFeature.Action.teach(.declineTapped), .askAgainTapped] {
            let store = makeStore(teach: ScreenGuideTeachFeature.State(goal: "Q"))
            await store.send(action)
            #expect(store.state.teach == nil)
        }
    }
}
