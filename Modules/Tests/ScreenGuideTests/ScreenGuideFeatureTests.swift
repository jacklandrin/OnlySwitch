import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

@MainActor
struct ScreenGuideFeatureTests {
    private nonisolated static let context = ScreenGuideContext(pid: 42, appName: "Notes", windowID: 7, displayID: 1)
    private nonisolated static let frame = CGRect(x: 0, y: 0, width: 1000, height: 1000)
    private nonisolated static let destination = ScreenGuideDestination(id: "claude", displayName: "Claude")
    private nonisolated static let pointing = #"{"answer":"Here","target":{"label":"OK","confidence":"high","box":{"x":0.5,"y":0.5,"width":0.1,"height":0.1}}}"#

    private func makeStore(
        phase: ScreenGuideFeature.Phase = .asking, question: String = "",
        clock: any Clock<Duration> = ImmediateClock(),
        _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<ScreenGuideFeature> {
        var state = ScreenGuideFeature.State()
        state.context = Self.context
        state.phase = phase
        state.question = question
        return TestStore(initialState: state) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideModel.destination = { Self.destination }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: Self.frame) }
            $0.screenGuideScreen.elements = { _ in [] }
            $0.screenGuideScreen.windowFrame = { _ in Self.frame }
            configure(&$0)
        }
    }

    @Test func gatesInOrder() async {
        let model = LockIsolated<ScreenGuideDestination?>(nil)
        let consent = LockIsolated(false)
        let recording = LockIsolated(false)
        let prompts = LockIsolated(0)
        let store = makeStore {
            $0.screenGuideModel.destination = { model.value }
            $0.screenGuidePreferences.hasConsent = { _ in consent.value }
            $0.screenGuidePreferences.recordConsent = { id in consent.setValue(id == "claude") }
            $0.screenGuideScreen.hasScreenRecording = { recording.value }
            $0.screenGuideScreen.requestScreenRecording = { prompts.withValue { $0 += 1 }; recording.setValue(true) }
        }
        await store.send(.invoked(Self.context)) { $0.phase = .needsModel }
        model.setValue(Self.destination)
        await store.send(.retryTapped) { $0.phase = .needsConsent(Self.destination) }
        await store.send(.consentAccepted) { $0.phase = .needsScreenRecording }
        #expect(prompts.value == 0)
        await store.send(.allowRecordingTapped)
        await store.receive(\.retryTapped) { $0.phase = .asking }
        #expect(prompts.value == 1)
    }

    @Test func permissionIsCheckedAgainOnEachQuestion() async {
        let store = makeStore(question: "Where?") { $0.screenGuideScreen.hasScreenRecording = { false } }
        await store.send(.submitTapped) { $0.phase = .needsScreenRecording }
    }

    @Test func blankQuestionsAreIgnored() async {
        await makeStore(question: "  \n").send(.submitTapped)
    }

    @Test func aTextAnswerHasNoHighlight() async {
        let store = makeStore(question: "What?", clock: TestClock()) {
            $0.screenGuideModel.ask = { request in
                #expect(request.jpeg == Data([1]))
                #expect(request.prompt.contains("What?") && request.prompt.contains("Notes"))
                return #"{"answer":"A note"}"#
            }
        }
        await store.send(.submitTapped) { $0.phase = .thinking }
        await store.receive(\.resolved) { $0.phase = .answered("A note") }
    }

    @Test func theHighlightClearsWhenTheWindowMoves() async {
        let clock = TestClock()
        let window = LockIsolated<CGRect?>(Self.frame)
        let store = makeStore(question: "Where?", clock: clock) {
            $0.screenGuideModel.ask = { _ in Self.pointing }
            $0.screenGuideScreen.windowFrame = { _ in window.value }
        }
        await store.send(.submitTapped) { $0.phase = .thinking }
        await store.receive(\.resolved) {
            $0.phase = .answered("Here")
            $0.highlight = CGRect(x: 500, y: 500, width: 100, height: 100)
        }
        await clock.advance(by: .milliseconds(500))
        window.setValue(Self.frame.offsetBy(dx: 5, dy: 0))
        await clock.advance(by: .milliseconds(500))
        await store.receive(\.highlightExpired) { $0.highlight = nil }
    }

    @Test func aClosedWindowGivesTextOnly() async {
        let store = makeStore(question: "Where?", clock: TestClock()) {
            $0.screenGuideModel.ask = { _ in Self.pointing }
            $0.screenGuideScreen.windowFrame = { _ in nil }
        }
        await store.send(.submitTapped) { $0.phase = .thinking }
        await store.receive(\.resolved) { $0.phase = .answered("Here") }
    }

    @Test(arguments: [ScreenGuideFailure.visionUnsupported, .missingCredentials, .requestFailed])
    func failuresAreShownWithoutARetry(failure: ScreenGuideFailure) async {
        let calls = LockIsolated(0)
        let store = makeStore(question: "Where?", clock: TestClock()) {
            $0.screenGuideModel.ask = { _ in calls.withValue { $0 += 1 }; throw failure }
        }
        await store.send(.submitTapped) { $0.phase = .thinking }
        await store.receive(\.failed) { $0.phase = .failed(failure) }
        #expect(calls.value == 1)
        await store.send(.retryTapped) { $0.phase = .asking }
        #expect(store.state.question == "Where?")
    }

    @Test func slowModelsTimeOut() async {
        let clock = TestClock()
        let store = makeStore(question: "Where?", clock: clock) {
            $0.screenGuideModel.ask = { _ in try await Task.never() }
        }
        await store.send(.submitTapped) { $0.phase = .thinking }
        await clock.advance(by: ScreenGuideFeature.timeout)
        await store.receive(\.failed) { $0.phase = .failed(.timedOut) }
    }

    @Test func dismissingCancelsTheRequest() async {
        let store = makeStore(question: "Where?", clock: TestClock()) {
            $0.screenGuideModel.ask = { _ in try await Task.never() }
        }
        await store.send(.submitTapped) { $0.phase = .thinking }
        await store.send(.dismissTapped) {
            $0.context = nil
            $0.phase = .asking
            $0.question = ""
        }
    }

    @Test func nothingIsSentWhenTheDestinationChangesDuringCapture() async {
        let destination = LockIsolated(Self.destination)
        let other = ScreenGuideDestination(id: "openai|example.com", displayName: "OpenAI (example.com)")
        let calls = LockIsolated(0)
        let store = makeStore(question: "Where?", clock: TestClock()) {
            $0.screenGuideModel.destination = { destination.value }
            $0.screenGuidePreferences.hasConsent = { $0 == Self.destination.id }
            $0.screenGuideScreen.capture = { _, _ in
                destination.setValue(other)
                return ScreenGuideCapture(jpeg: Data([1]), frame: Self.frame)
            }
            $0.screenGuideModel.ask = { _ in calls.withValue { $0 += 1 }; return Self.pointing }
        }
        await store.send(.submitTapped) { $0.phase = .thinking }
        await store.receive(\.consentMissing) { $0.phase = .needsConsent(other) }
        #expect(calls.value == 0)
    }

    @Test(arguments: [nil, CGRect(x: 40, y: 0, width: 1000, height: 1000)])
    func aDisplayAnswerDoesNotPointAtAWindowThatChanged(later: CGRect?) async {
        let window = LockIsolated<CGRect?>(Self.frame)
        let store = makeStore(question: "Where?", clock: TestClock()) {
            $0.screenGuideScreen.windowFrame = { _ in window.value }
            $0.screenGuideModel.ask = { _ in window.setValue(later); return Self.pointing }
        }
        await store.send(.binding(.set(\.captureScope, .display))) { $0.captureScope = .display }
        await store.send(.submitTapped) { $0.phase = .thinking }
        await store.receive(\.resolved) { $0.phase = .answered("Here") }
    }

    @Test func aLatePermissionReplyDoesNotInterruptAQuestion() async {
        await makeStore(phase: .thinking, question: "Where?").send(.retryTapped)
    }

    @Test func settingsReflectPermissionsAndResetConsent() async {
        let consent = LockIsolated(true)
        let store = TestStore(initialState: ScreenGuideSettingsFeature.State()) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuideModel.destination = { Self.destination }
            $0.screenGuidePreferences.scope = { .display }
            $0.screenGuidePreferences.hasConsent = { _ in consent.value }
            $0.screenGuidePreferences.resetConsent = { consent.setValue(false) }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.hasAccessibility = { false }
        }
        await store.send(.refresh) {
            $0.captureScope = .display
            $0.destination = Self.destination
            $0.hasConsent = true
            $0.hasScreenRecording = true
        }
        await store.send(.resetConsentTapped) { $0.hasConsent = false }
    }
}
