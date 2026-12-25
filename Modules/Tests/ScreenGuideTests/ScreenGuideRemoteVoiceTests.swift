import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Speaking to Skywalk through a paired iPhone.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideRemoteVoiceTests {
    private typealias Feature = ScreenGuideFeature
    private nonisolated static let answer = ScreenGuideFeature.Phase.answered("A")
    private nonisolated static let turn = ScreenGuideTurn(question: "Q", answer: "A", destinationID: "claude")
    private nonisolated static let step = ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("Everything"))

    /// The engine is told what the user knew.
    private nonisolated static var confirmed: ScreenGuideStep {
        var step = step
        step.confirmed = [.deletes]
        return step
    }

    private func makeWorld(_ locale: String = "en-US") -> InstantWorld {
        let world = InstantWorld()
        world.readiness.setValue(.ready(ScreenGuideSpeechLocale(identifier: locale, engine: .speech)))
        world.speaks.setValue(false)
        return world
    }

    private func closedPanel(_ world: InstantWorld? = nil) -> InstantPanel {
        InstantPanel(world ?? makeWorld()) { $0.context = nil }
    }

    private func answeredPanel() -> InstantPanel {
        InstantPanel(makeWorld(), turns: [Self.turn]) { $0.phase = Self.answer }
    }

    /// The run waits for its model, or for the user when a stage says so.
    private func runningPanel(
        _ world: InstantWorld? = nil, stage: ScreenGuideActFeature.Stage = .looking, isArmed: Bool = true, opensPanel: Bool = false
    ) -> InstantPanel {
        InstantPanel(world ?? makeWorld(), turns: [Self.turn]) { state in
            state.phase = Self.answer
            var act = ScreenGuideActFeature.State(context: ActFixture.context, goal: "Make a note")
            act.run = UUID(0)
            act.stage = stage
            act.generation = 1
            act.isArmed = isArmed
            act.last = .init(observation: InstantWorld.page, unchanged: 0)
            state.act = act
            state.interjection = ScreenGuideInterjection()
            state.opensPanel = opensPanel
        }
    }

    private func press(_ panel: InstantPanel, from source: ScreenGuideVoiceSource = .remote) async {
        await panel.store.send(.voice(.pressed(InstantWorld.safari, from: source)))
        await panel.settle()
    }

    /// Pressed, held for long enough, and recording.
    private func speak(_ panel: InstantPanel, _ words: String = "What is", from source: ScreenGuideVoiceSource = .remote) async {
        await press(panel, from: source)
        panel.world.speech.continuation.yield(.started)
        panel.world.speech.continuation.yield(.partial(words))
        await panel.settle()
        await panel.world.clock.advance(by: Feature.minimumHold)
        await panel.settle()
    }

    private func say(_ words: String, to panel: InstantPanel) async {
        await speak(panel, words)
        await panel.store.send(.voice(.remoteReleased))
        await panel.settle()
        panel.world.speech.continuation.yield(.finished(words))
        await panel.settle()
    }

    /// What is recorded or transcribed right now, for a question or for a run.
    private func recording(_ panel: InstantPanel) -> ScreenGuideListening? {
        if let listening = panel.state.interjection?.listening { return listening }
        if case let .listening(listening) = panel.state.phase { return listening }
        return nil
    }

    // MARK: Asking

    @Test func thePhoneAsksAQuestion() async {
        let panel = closedPanel()
        await speak(panel)
        #expect(panel.state.remoteVoice == .listening && panel.state.context == InstantWorld.safari)
        await panel.store.send(.voice(.remoteReleased))
        await panel.settle()
        #expect(panel.state.remoteVoice == .transcribing && panel.state.phase == .transcribing("What is"))
        #expect(panel.world.finished.value == [.remote])
        panel.world.speech.continuation.yield(.finished("What is this?"))
        await panel.until("the answer") { panel.state.phase == .answered("From the model") }
        #expect(panel.state.remoteVoice == .finished && panel.world.sources.value == [.remote])
        #expect(panel.world.requests.value.count == 1)
        #expect(panel.world.requests.value.first?.prompt.contains("Question: What is this?") == true)
        await panel.close()
    }

    @Test(arguments: [ScreenGuideMicrophoneAccess.undetermined, .denied], [true, false])
    func thePhoneNeedsNoMacMicrophone(access: ScreenGuideMicrophoneAccess, isRunning: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        panel.world.microphone.setValue(access)
        await press(panel)
        #expect(panel.state.remoteVoice == .listening && recording(panel) != nil && panel.world.sources.value == [.remote])
        await panel.close()
    }

    /// Only the phone knows how long its button was held.
    @Test(arguments: [true, false])
    func aHoldSqueezedByTheNetworkStillCounts(isRunning: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await panel.store.send(.voice(.pressed(InstantWorld.safari, from: .remote)))
        await panel.store.send(.voice(.remoteReleased))
        await panel.settle()
        #expect(panel.state.remoteVoice == .transcribing && panel.world.finished.value == [.remote])
        panel.world.speech.continuation.yield(.finished("Make it blue"))
        if isRunning {
            await panel.until("the message") { panel.state.act?.messages == ["Make a note", "Make it blue"] }
        } else {
            await panel.until("the question") { panel.state.question == "Make it blue" }
        }
        #expect(panel.state.remoteVoice == .finished)
        await panel.close()
    }

    /// Its audio is kept until the recognizer is ready, so nobody has to wait before speaking.
    @Test(arguments: [true, false])
    func aRecordingFromThePhoneIsRunningAtOnce(isRunning: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await press(panel)
        #expect(recording(panel)?.isRecording == true)
        await panel.close()
    }

    @Test func theLongestRecordingEndsThePhonesToo() async {
        let panel = closedPanel()
        await speak(panel)
        await panel.world.clock.advance(by: Feature.maximumHold)
        await panel.until("the end of the recording") { panel.state.remoteVoice == .transcribing }
        #expect(panel.world.finished.value == [.remote])
        await panel.close()
    }

    // MARK: Two microphones

    @Test(arguments: [true, false])
    func theMacKeyUpDoesNotEndThePhone(isRunning: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await speak(panel)
        await panel.store.send(.voice(.released))
        await panel.settle()
        #expect(panel.state.remoteVoice == .listening && recording(panel) != nil && panel.world.finished.value.isEmpty)
        await panel.store.send(.voice(.remoteReleased))
        await panel.settle()
        #expect(panel.state.remoteVoice == .transcribing && panel.world.finished.value == [.remote])
        await panel.close()
    }

    @Test(arguments: [ScreenGuideFeature.VoiceAction.remoteReleased, .remoteCancelled], [true, false])
    func thePhoneDoesNotEndTheMacKey(action: ScreenGuideFeature.VoiceAction, isRunning: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await speak(panel, from: .mac)
        await panel.store.send(.voice(action))
        await panel.settle()
        #expect(recording(panel) != nil && panel.state.isTalkKeyDown && panel.state.remoteVoice == nil)
        #expect(panel.world.finished.value.isEmpty && panel.state.context != nil)
        await panel.store.send(.voice(.released))
        await panel.settle()
        #expect(panel.world.finished.value == [.mac])
        await panel.close()
    }

    @Test(arguments: [true, false], [true, false])
    func thePhoneIsRefusedWhileTheMacListens(isRunning: Bool, isTranscribing: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await speak(panel, from: .mac)
        if isTranscribing { await panel.store.send(.voice(.released)) }
        await panel.settle()
        let phase = panel.state.phase, interjection = panel.state.interjection
        await press(panel)
        #expect(panel.state.remoteVoice == .busy)
        #expect(panel.state.phase == phase && panel.state.interjection == interjection && panel.world.sources.value == [.mac])
        // The phone lets go. Nothing of the Mac's recording ends with it.
        await panel.store.send(.voice(.remoteCancelled))
        await panel.settle()
        #expect(panel.state.phase == phase && panel.state.interjection == interjection)
        await panel.close()
    }

    @Test(arguments: [true, false], [true, false])
    func theMacKeyIsIgnoredWhileThePhoneListens(isRunning: Bool, isTranscribing: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await speak(panel)
        if isTranscribing { await panel.store.send(.voice(.remoteReleased)) }
        await panel.settle()
        let phase = panel.state.phase, interjection = panel.state.interjection
        await press(panel, from: .mac)
        await panel.store.send(.voice(.released))
        await panel.settle()
        #expect(panel.state.remoteVoice == (isTranscribing ? .transcribing : .listening))
        #expect(panel.state.phase == phase && panel.state.interjection == interjection && panel.world.sources.value == [.remote])
        await panel.close()
    }

    @Test(arguments: [true, false])
    func busyWithALessonOrSwitches(isLesson: Bool) async {
        let panel = InstantPanel(makeWorld()) { state in
            state.phase = Self.answer
            if isLesson {
                state.teach = ScreenGuideTeachFeature.State(goal: "Q")
                state.teach?.stage = .looking
            } else {
                state.plan = ScreenGuideActionPlan([])
                state.plan?.stage = .running
            }
        }
        await press(panel)
        #expect(panel.state.remoteVoice == .busy && panel.state.phase == Self.answer && panel.world.count("listen") == 0)
        #expect(panel.state.teach?.isRunning == (isLesson ? true : nil))
        await panel.close()
    }

    // MARK: Cancelling

    /// Nobody at the Mac asked for a panel, and a part of a question is never sent.
    @Test func cancelClosesThePanelThePhoneOpened() async {
        let panel = closedPanel()
        await speak(panel)
        await panel.store.send(.voice(.remoteCancelled))
        panel.world.speech.continuation.yield(.finished("What is"))
        await panel.settle()
        #expect(panel.state.context == nil && panel.state.remoteVoice == .cancelled && !panel.state.isTalkKeyDown)
        #expect(panel.world.requests.value.isEmpty && panel.world.finished.value.isEmpty)
        await panel.close()
    }

    @Test func cancelKeepsThePreviousAnswer() async {
        let panel = answeredPanel()
        await speak(panel)
        #expect(panel.state.phase.isListening)
        await panel.store.send(.voice(.remoteCancelled))
        panel.world.speech.continuation.yield(.finished("What is"))
        await panel.settle()
        #expect(panel.state.phase == Self.answer && panel.state.turns == [Self.turn] && panel.state.context != nil)
        #expect(panel.state.remoteVoice == .cancelled && panel.world.requests.value.isEmpty)
        await panel.close()
    }

    @Test func cancelDuringARunLetsItGoOn() async {
        let panel = runningPanel()
        await speak(panel, "Make it")
        #expect(panel.state.act?.isHolding == true)
        await panel.store.send(.voice(.remoteCancelled))
        panel.world.speech.continuation.yield(.finished("Make it blue"))
        await panel.settle()
        #expect(panel.state.act?.isRunning == true && panel.state.act?.isHolding == false && panel.state.act?.messages == ["Make a note"])
        #expect(panel.state.remoteVoice == .cancelled && panel.state.phase == Self.answer && panel.state.interjection?.listening == nil)
        await panel.close()
    }

    /// The step stays, and a yes that follows is for it.
    @Test func cancelKeepsAWaitingStep() async {
        let panel = runningPanel(stage: .confirming(Self.step, [.deletes]))
        await speak(panel, "Yes")
        await panel.store.send(.voice(.remoteCancelled))
        await panel.settle()
        #expect(panel.state.act?.isWaiting == true && panel.state.act?.isHolding == false && panel.world.steps.value.isEmpty)
        #expect(panel.state.act?.messages == ["Make a note"])
        await panel.world.clock.advance(by: Feature.armDelay)
        await panel.settle()
        panel.world.hearAgain()
        await say("Confirm", to: panel)
        await panel.until("the step") { panel.world.steps.value == [Self.confirmed] }
        await panel.close()
    }

    /// The panel was opened by an earlier press, whose question has started a run.
    @Test func aRunThatEndsDoesNotCloseThePanelOnCancel() async {
        let panel = runningPanel(opensPanel: true)
        await speak(panel)
        await panel.store.send(.act(.interrupted(.blocked(.leftApp))))
        await panel.settle()
        await panel.store.send(.voice(.remoteCancelled))
        await panel.settle()
        #expect(panel.state.context != nil && panel.state.phase == Self.answer && panel.state.act?.isRunning == false)
        #expect(panel.state.remoteVoice == .cancelled)
        await panel.close()
    }

    // MARK: Answering a step

    /// The same judgement as for the Mac's microphone.
    @Test(arguments: [("Confirm", "en-US"), ("确认。", "zh-CN")])
    func aYesFromThePhoneConfirmsTheStepOnce(words: String, locale: String) async {
        let panel = runningPanel(makeWorld(locale), stage: .confirming(Self.step, [.deletes]))
        await say(words, to: panel)
        await panel.until("the step") { panel.world.steps.value == [Self.confirmed] }
        await panel.settle()
        #expect(panel.world.steps.value == [Self.confirmed] && panel.state.act?.messages == ["Make a note"])
        #expect(panel.state.remoteVoice == .finished)
        await panel.close()
    }

    /// The whole press arrives before the recognizer is ready.
    @Test func aYesSqueezedByTheNetworkConfirms() async {
        let panel = runningPanel(stage: .confirming(Self.step, [.deletes]))
        await panel.store.send(.voice(.pressed(InstantWorld.safari, from: .remote)))
        await panel.store.send(.voice(.remoteReleased))
        await panel.settle()
        panel.world.speech.continuation.yield(.finished("Confirm"))
        await panel.until("the step") { panel.world.steps.value == [Self.confirmed] }
        await panel.close()
    }

    @Test(arguments: [("Conform", "en-US"), ("嗯", "zh-CN"), ("确人", "zh-CN")])
    func anUnclearYesFromThePhoneIsShownAndSaidAgain(words: String, locale: String) async {
        let panel = runningPanel(makeWorld(locale), stage: .confirming(Self.step, [.deletes]))
        await say(words, to: panel)
        #expect(panel.state.interjection?.heard?.words == words && panel.state.remoteVoice == .finished)
        #expect(panel.state.act?.isWaiting == true && panel.state.act?.isHolding == false)
        #expect(panel.world.steps.value.isEmpty && panel.state.act?.messages == ["Make a note"])
        await panel.close()
    }

    @Test func aMisheardYesFromThePhoneConfirmsWhatDeletesNothing() async {
        let panel = runningPanel(makeWorld("zh-CN"), stage: .confirming(Self.step, []))
        await say("确人", to: panel)
        await panel.until("the step") { panel.world.steps.value == [Self.step] }
        await panel.close()
    }

    @Test func anotherRequestFromThePhoneIsAMessage() async {
        let panel = runningPanel(stage: .confirming(Self.step, [.deletes]))
        await say("Use red", to: panel)
        await panel.until("the message") { panel.state.act?.messages == ["Make a note", "Use red"] }
        #expect(panel.world.steps.value.isEmpty && panel.state.interjection?.heard == nil)
        await panel.close()
    }

    @Test func aYesToAStepThatWasNotReadyDoesNotConfirm() async {
        let panel = runningPanel(stage: .confirming(Self.step, [.deletes]), isArmed: false)
        await say("Confirm", to: panel)
        #expect(panel.world.steps.value.isEmpty && panel.state.act?.isWaiting == true)
        #expect(panel.state.interjection?.heard?.words == "Confirm" && panel.state.act?.messages == ["Make a note"])
        await panel.close()
    }

    // MARK: What the phone is told

    enum Missing: CaseIterable { case consent, download, language }

    @Test(arguments: Missing.allCases)
    func notReadyIsReportedAndFreesTheKey(missing: Missing) async {
        let world = makeWorld()
        let locale = ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)
        let expected: ScreenGuideFeature.Phase
        switch missing {
        case .consent:
            world.hasConsent.setValue(false)
            expected = .needsConsent(InstantWorld.model)
        case .download:
            world.readiness.setValue(.needsDownload(locale))
            expected = .needsSpeechDownload(locale)
        case .language:
            world.readiness.setValue(.unsupported)
            expected = .speechUnsupported
        }
        let panel = closedPanel(world)
        await press(panel)
        #expect(panel.state.remoteVoice == .notReady && panel.state.phase == expected && !panel.state.isTalkKeyDown)
        #expect(panel.state.context != nil && world.count("listen") == 0)
        await panel.close()
    }

    @Test func notReadyAfterAQuickRelease() async {
        let world = makeWorld()
        let locale = ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)
        world.readiness.setValue(.needsDownload(locale))
        let panel = closedPanel(world)
        await panel.store.send(.voice(.pressed(InstantWorld.safari, from: .remote)))
        await panel.store.send(.voice(.remoteReleased))
        await panel.settle()
        #expect(panel.state.phase == .needsSpeechDownload(locale) && panel.state.remoteVoice == .notReady)
        await panel.close()
    }

    @Test(arguments: [true, false])
    func silenceIsReported(isRunning: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await say(" ", to: panel)
        #expect(panel.state.remoteVoice == .failed(.noSpeech) && panel.state.question.isEmpty)
        #expect(panel.state.act?.messages == (isRunning ? ["Make a note"] : nil))
        await panel.close()
    }

    @Test(arguments: [true, false])
    func aFailureIsReported(isRunning: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await speak(panel)
        await panel.store.send(.voice(.remoteReleased))
        panel.world.speech.continuation.finish(throwing: ScreenGuideVoiceFailure.recordingFailed)
        await panel.until("the failure") { panel.state.remoteVoice == .failed(.recordingFailed) }
        #expect(panel.state.act?.isRunning == (isRunning ? true : nil))
        await panel.close()
    }

    @Test(arguments: [true, false], [true, false])
    func theLockScreenIsReported(isRunning: Bool, isTranscribing: Bool) async {
        let panel = isRunning ? runningPanel() : closedPanel()
        await speak(panel)
        if isTranscribing { await panel.store.send(.voice(.remoteReleased)) }
        await panel.store.send(.voice(.interrupted))
        panel.world.speech.continuation.yield(.finished("What is this?"))
        await panel.settle()
        #expect(panel.state.remoteVoice == .interrupted && recording(panel) == nil && !panel.state.isTalkKeyDown)
        #expect(!panel.state.phase.isWaitingForReply && panel.state.act?.isRunning != true)
        await panel.close()
    }

    @Test func closingThePanelIsReported() async {
        let panel = closedPanel()
        await speak(panel)
        await panel.store.send(.dismissTapped)
        await panel.settle()
        #expect(panel.state.remoteVoice == .cancelled && panel.state.context == nil)
        await panel.close()
    }

    @Test func stoppingARunThatWaitsIsReported() async {
        let panel = runningPanel(stage: .confirming(Self.step, [.deletes]))
        await speak(panel, "Yes")
        await panel.store.send(.act(.stopTapped))
        await panel.settle()
        #expect(panel.state.remoteVoice == .cancelled && !panel.state.isTalkKeyDown && panel.world.steps.value.isEmpty)
        await panel.close()
    }

    @Test func aRunThatEndsMeanwhileKeepsListening() async {
        let panel = runningPanel()
        await speak(panel)
        await panel.store.send(.act(.interrupted(.blocked(.leftApp))))
        await panel.settle()
        #expect(panel.state.remoteVoice == .listening && panel.state.phase.isListening && panel.world.count("listen") == 1)
        await panel.store.send(.voice(.remoteReleased))
        await panel.settle()
        panel.world.speech.continuation.yield(.finished("What is this?"))
        await panel.until("the answer") { panel.state.phase == .answered("From the model") }
        #expect(panel.state.remoteVoice == .finished)
        await panel.close()
    }

    @Test(arguments: [ScreenGuideFeature.VoiceAction.remoteReleased, .remoteCancelled])
    func aLateReleaseOrCancelDoesNothing(action: ScreenGuideFeature.VoiceAction) async {
        let panel = closedPanel()
        await say("What is this?", to: panel)
        await panel.until("the answer") { panel.state.phase == .answered("From the model") }
        await panel.settle()
        let before = panel.state
        await panel.store.send(.voice(action))
        await panel.settle()
        #expect(panel.state == before)
        await panel.close()
    }
}
