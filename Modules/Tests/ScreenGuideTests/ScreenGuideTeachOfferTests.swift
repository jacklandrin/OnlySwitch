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
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { true }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.actsWithoutConfirming = { false }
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
            $0.screenGuidePreferences.allowsAppControl = { false }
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

    /// The report of a lesson or a run is still being read when the user wants to speak, or locks the Mac.
    @Test(arguments: [true, false], [ScreenGuideFeature.VoiceAction.pressed(ActFixture.context), .interrupted])
    func theReportIsSilencedAtOnce(isLesson: Bool, by action: ScreenGuideFeature.VoiceAction) async {
        let speaking = LockIsolated<Bool?>(nil)
        let store = makeStore(teach: isLesson ? running() : nil) {
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.read = { _, _ in }
            $0.screenGuideSpeaker.speak = { _ in
                speaking.setValue(true)
                try? await Task.never()
                speaking.setValue(false)
            }
            $0.screenGuideVoice.microphone = { .allowed }
            $0.screenGuideVoice.readiness = { _ in .ready(ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)) }
            $0.screenGuideVoice.listen = { _, _ in .never }
        }
        if isLesson {
            await store.send(.teach(.timeIsUp))
        } else {
            store.dependencies.screenGuideModel.stream = answering { _ in #"{"answer":"A","act":true}"# }
            await store.send(.submitTapped)
            await store.receive(\.resolved)
            await store.send(.act(.armed(nil)))
            store.dependencies.screenGuidePreferences.allowsAct = { false }
            await store.send(.act(.startTapped))
        }
        for _ in 0..<1000 where speaking.value == nil { await Task.yield() }
        #expect(speaking.value == true)
        await store.send(.voice(action))
        for _ in 0..<1000 where speaking.value == true { await Task.yield() }
        #expect(speaking.value == false)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func aSlipOfTheTalkKeyNeverBringsBackAnOfferThatIsArmed() async {
        let clock = TestClock()
        let store = makeStore(clock: clock, teach: ScreenGuideTeachFeature.State(goal: "Q")) {
            $0.screenGuidePreferences.allowsOpenListening = { false }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuideVoice.microphone = { .allowed }
            $0.screenGuideVoice.readiness = { _ in .ready(ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)) }
            $0.screenGuideVoice.listen = { _, _ in .never }
        }
        await store.send(.teach(.appeared))
        await clock.advance(by: .milliseconds(500))
        await store.send(.voice(.pressed(ActFixture.context)))
        await clock.advance(by: .milliseconds(250))
        await store.receive(\.teach.armed)
        await store.send(.voice(.released))
        await store.receive(\.teach.appeared)
        #expect(store.state.phase == .answered("In two steps.") && store.state.teach?.isArmed == false)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.teach.armed)
        #expect(store.state.teach?.isArmed == true)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func decliningAndTheNextQuestionRemoveTheOffer() async {
        for action in [ScreenGuideFeature.Action.teach(.declineTapped), .askAgainTapped] {
            let store = makeStore(teach: ScreenGuideTeachFeature.State(goal: "Q"))
            await store.send(action)
            #expect(store.state.teach == nil)
        }
    }
}
