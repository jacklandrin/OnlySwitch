import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

@MainActor
struct ScreenGuideVoiceTests {
    private nonisolated static let context = ScreenGuideContext(pid: 42, appName: "Notes", windowID: 7, displayID: 1)
    private nonisolated static let locale = ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)

    private struct Recorder {
        let events = AsyncThrowingStream.makeStream(of: ScreenGuideVoiceEvent.self)
        let listens = LockIsolated(0)
        let finishes = LockIsolated(0)
    }

    private func makeStore(
        _ recorder: Recorder, clock: TestClock<Duration>, _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<ScreenGuideFeature> {
        TestStore(initialState: ScreenGuideFeature.State()) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideModel.stream = answering { _ in #"{"answer":"A note"}"# }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.allowsOpenListening = { false }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.allowsAct = { false }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: .zero) }
            $0.screenGuideScreen.windowFrame = { _ in .zero }
            $0.screenGuideVoice.microphone = { .allowed }
            $0.screenGuideVoice.readiness = { _ in .ready(Self.locale) }
            $0.screenGuideVoice.listen = { _, _ in recorder.listens.withValue { $0 += 1 }; return recorder.events.stream }
            $0.screenGuideVoice.finish = { _ in recorder.finishes.withValue { $0 += 1 } }
            configure(&$0)
        }
    }

    private func press(_ store: TestStoreOf<ScreenGuideFeature>) async {
        await store.send(.voice(.pressed(Self.context))) {
            $0.context = Self.context
            $0.opensPanel = true
            $0.isTalkKeyDown = true
            $0.phase = .listening(ScreenGuideListening())
        }
        await store.receive(\.voice.ready) { $0.spokenIn = "en-US" }
    }

    private func hold(_ store: TestStoreOf<ScreenGuideFeature>, _ clock: TestClock<Duration>) async {
        await clock.advance(by: ScreenGuideFeature.minimumHold)
        await store.receive(\.voice.heldLongEnough) { $0.isHeldLongEnough = true }
    }

    @Test func holdingSpeakingAndReleasingAsksTheQuestion() async {
        let recorder = Recorder(), clock = TestClock()
        let store = makeStore(recorder, clock: clock) {
            $0.screenGuideModel.stream = answering { #expect($0.prompt.contains("What is this?")); return #"{"answer":"A note"}"# }
        }
        await press(store)
        await store.send(.voice(.pressed(Self.context)))
        recorder.events.continuation.yield(.started)
        await store.receive(\.voice.event) { $0.phase = .listening(.init(isRecording: true)) }
        recorder.events.continuation.yield(.partial("What is"))
        await store.receive(\.voice.event) { $0.phase = .listening(.init(isRecording: true, transcript: "What is")) }
        await hold(store, clock)
        await store.send(.voice(.released)) {
            $0.isTalkKeyDown = false
            $0.phase = .transcribing("What is")
        }
        recorder.events.continuation.yield(.finished(" What is this? "))
        await store.receive(\.voice.event) {
            $0.question = "What is this?"
            $0.phase = .thinking
            $0.request = 1
        }
        await store.receive(\.resolved) { $0.finish("A note") }
        #expect(recorder.listens.value == 1 && recorder.finishes.value == 1)
    }

    @Test func aShortPressOpensTheTextFieldAndSendsNothing() async {
        let recorder = Recorder(), clock = TestClock()
        let store = makeStore(recorder, clock: clock)
        await press(store)
        await clock.advance(by: .milliseconds(200))
        await store.send(.voice(.released)) {
            $0.isTalkKeyDown = false
            $0.phase = .asking
        }
        await store.send(.voice(.event(.finished("late"))))
        await store.finish()
        #expect(recorder.finishes.value == 0)
    }

    @Test(arguments: [ScreenGuideMicrophoneAccess.undetermined, .denied])
    func thePressThatFindsNoPermissionNeverRecords(access: ScreenGuideMicrophoneAccess) async {
        let recorder = Recorder()
        let prompts = LockIsolated(0)
        let store = makeStore(recorder, clock: TestClock()) {
            $0.screenGuideVoice.microphone = { access }
            $0.screenGuideVoice.requestMicrophone = { prompts.withValue { $0 += 1 } }
        }
        await store.send(.voice(.pressed(Self.context))) {
            $0.context = Self.context
            $0.opensPanel = true
            $0.isTalkKeyDown = true
            $0.phase = .needsMicrophone(access)
        }
        await store.send(.voice(.released)) { $0.isTalkKeyDown = false }
        #expect(prompts.value == 0 && recorder.listens.value == 0)
        await store.send(.voice(.allowMicrophoneTapped))
        await store.receive(\.retryTapped) { $0.phase = .asking }
        #expect(prompts.value == 1 && recorder.listens.value == 0)
    }

    @Test func consentComesBeforeTheMicrophone() async {
        let recorder = Recorder()
        let store = makeStore(recorder, clock: TestClock()) {
            $0.screenGuidePreferences.hasConsent = { _ in false }
            $0.screenGuideVoice.microphone = { Issue.record("Must not be read"); return .allowed }
        }
        await store.send(.voice(.pressed(Self.context))) {
            $0.context = Self.context
            $0.opensPanel = true
            $0.isTalkKeyDown = true
            $0.phase = .needsConsent(ScreenGuideDestination(id: "claude", displayName: "Claude"))
        }
        await store.send(.voice(.released)) { $0.isTalkKeyDown = false }
        #expect(recorder.listens.value == 0)
    }

    @Test func aLostKeyUpEndsAtTheLimit() async {
        let recorder = Recorder(), clock = TestClock()
        let store = makeStore(recorder, clock: clock)
        await press(store)
        recorder.events.continuation.yield(.started)
        await store.receive(\.voice.event) { $0.phase = .listening(.init(isRecording: true)) }
        await hold(store, clock)
        await clock.advance(by: ScreenGuideFeature.maximumHold - ScreenGuideFeature.minimumHold)
        await store.receive(\.voice.maximumReached) {
            $0.isTalkKeyDown = false
            $0.phase = .transcribing("")
        }
        await store.send(.voice(.released))
        await clock.advance(by: ScreenGuideFeature.transcriptionTimeout)
        await store.receive(\.voice.failed) { $0.phase = .voiceFailed(.recordingFailed) }
    }

    @Test func silenceIsReported() async {
        let recorder = Recorder(), clock = TestClock()
        let store = makeStore(recorder, clock: clock)
        await press(store)
        recorder.events.continuation.yield(.started)
        await store.receive(\.voice.event) { $0.phase = .listening(.init(isRecording: true)) }
        await hold(store, clock)
        await store.send(.voice(.released)) {
            $0.isTalkKeyDown = false
            $0.phase = .transcribing("")
        }
        recorder.events.continuation.yield(.finished(" "))
        await store.receive(\.voice.event) { $0.phase = .voiceFailed(.noSpeech) }
    }

    @Test(arguments: [ScreenGuideVoiceFailure.noInput, .microphoneMuted, .deviceChanged])
    func recordingProblemsHaveTheirOwnMessage(failure: ScreenGuideVoiceFailure) async {
        let recorder = Recorder()
        let store = makeStore(recorder, clock: TestClock())
        await press(store)
        recorder.events.continuation.finish(throwing: failure)
        await store.receive(\.voice.failed) { $0.phase = .voiceFailed(failure) }
        await store.send(.voice(.released)) { $0.isTalkKeyDown = false }
        await store.send(.retryTapped) { $0.phase = .asking }
    }

    @Test func dismissingOrSleepingDiscardsTheRecording() async {
        for action in [ScreenGuideFeature.Action.dismissTapped, .voice(.interrupted)] {
            let recorder = Recorder()
            let store = makeStore(recorder, clock: TestClock())
            await press(store)
            await store.send(action) { $0 = ScreenGuideFeature.State() }
            await store.send(.voice(.released))
            await store.finish()
            #expect(recorder.finishes.value == 0)
        }
    }

    @Test func anUnknownLanguageStillAllowsTyping() async {
        let store = makeStore(Recorder(), clock: TestClock()) { $0.screenGuideVoice.readiness = { _ in .unsupported } }
        await store.send(.voice(.pressed(Self.context))) {
            $0.context = Self.context
            $0.opensPanel = true
            $0.isTalkKeyDown = true
            $0.phase = .listening(ScreenGuideListening())
        }
        await store.receive(\.voice.ready) { $0.phase = .speechUnsupported }
        await store.send(.voice(.released)) { $0.isTalkKeyDown = false }
        await store.send(.retryTapped) { $0.phase = .asking }
    }

    @Test func downloadsStartOnlyFromTheButton() async {
        let downloads = LockIsolated(0)
        let store = makeStore(Recorder(), clock: TestClock()) {
            $0.screenGuideVoice.readiness = { _ in .needsDownload(Self.locale) }
            $0.screenGuideVoice.download = { _ in
                downloads.withValue { $0 += 1 }
                return AsyncThrowingStream { $0.yield(0.5); $0.finish() }
            }
        }
        await store.send(.voice(.pressed(Self.context))) {
            $0.context = Self.context
            $0.opensPanel = true
            $0.isTalkKeyDown = true
            $0.phase = .listening(ScreenGuideListening())
        }
        await store.receive(\.voice.ready) { $0.phase = .needsSpeechDownload(Self.locale) }
        await store.send(.voice(.released)) { $0.isTalkKeyDown = false }
        #expect(downloads.value == 0)
        await store.send(.voice(.downloadTapped)) { $0.phase = .downloadingSpeech(0) }
        await store.receive(\.voice.downloadProgressed) { $0.phase = .downloadingSpeech(0.5) }
        await store.receive(\.retryTapped) { $0.phase = .asking }
    }

    @Test func pressingTheKeyStopsASpokenReply() async {
        let recorder = Recorder(), clock = TestClock()
        let spoken = LockIsolated<[String]>([]), stopped = LockIsolated(false)
        let store = makeStore(recorder, clock: clock) {
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.read = { _, sentences in
                for await sentence in sentences { spoken.withValue { $0.append(sentence) } }
                await withTaskCancellationHandler { try? await Task.never() } onCancel: { stopped.setValue(true) }
            }
        }
        await store.send(.invoked(Self.context)) { $0.context = Self.context }
        await store.send(.binding(.set(\.question, "What?"))) { $0.question = "What?" }
        await store.send(.submitTapped) { $0.phase = .thinking; $0.request += 1 }
        await store.receive(\.resolved) { $0.finish("A note") }
        while spoken.value.isEmpty { await Task.yield() }
        await store.send(.voice(.pressed(Self.context))) {
            $0.kept = .answered("A note")
            $0.isTalkKeyDown = true
            $0.phase = .listening(ScreenGuideListening())
        }
        await store.receive(\.voice.ready) { $0.spokenIn = "en-US" }
        #expect(spoken.value == ["A note"] && stopped.value)
        await store.send(.dismissTapped) { $0 = ScreenGuideFeature.State(); $0.request = 1 }
    }

    @Test func voiceOverReplacesTheSpokenReply() async {
        let store = makeStore(Recorder(), clock: TestClock()) {
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuideSpeaker.isVoiceOverOn = { true }
            $0.screenGuideSpeaker.read = { _, _ in Issue.record("Must stay silent") }
        }
        await store.send(.invoked(Self.context)) { $0.context = Self.context }
        await store.send(.binding(.set(\.question, "What?"))) { $0.question = "What?" }
        await store.send(.submitTapped) { $0.phase = .thinking; $0.request += 1 }
        await store.receive(\.resolved) { $0.finish("A note") }
    }

    @Test func anAnswerThatArrivesAfterLockingIsNotReadAloud() async {
        let answer = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(Recorder(), clock: TestClock()) {
            $0.screenGuideModel.stream = answering { _ in for await _ in answer.stream { break }; return #"{"answer":"A note"}"# }
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideSpeaker.read = { _, sentences in for await _ in sentences { Issue.record("Must stay silent") } }
        }
        await store.send(.invoked(Self.context)) { $0.context = Self.context }
        await store.send(.binding(.set(\.question, "What?"))) { $0.question = "What?" }
        await store.send(.submitTapped) { $0.phase = .thinking; $0.request += 1 }
        await store.send(.voice(.interrupted)) { $0.forgetsReply = true }
        answer.continuation.yield()
        // Shown, but no part of a conversation after the lock screen.
        await store.receive(\.resolved) { $0.phase = .answered("A note") }
    }
}
