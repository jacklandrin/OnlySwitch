import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// The microphone that stays open after a tap of the talk key.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideOpenListeningTests {
    private typealias Feature = ScreenGuideFeature
    private nonisolated static let step = ScreenGuideStep(
        generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("Everything")
    )

    /// A step of a run waits for a yes.
    private nonisolated static func waitingRun(_ state: inout Feature.State) {
        InstantPanel.run(&state)
        state.act?.stage = .confirming(step, [])
        // Without a look, the step would never be shown again after the tap, and so never be armed.
        state.act?.last = .init(observation: InstantWorld.page, unchanged: 0)
        state.act?.isArmed = true
    }

    // MARK: Beginning and ending

    @Test func aTapDoesNothingNewWhileTheSettingIsOff() async {
        let panel = InstantPanel.open()
        panel.world.opens.setValue(false)
        await panel.tap()
        #expect(panel.state.phase == .asking && panel.world.count("listen") == 1)
        panel.expectClosed()
        await panel.close()
    }

    @Test func withVoiceOverATapOpensNothing() async {
        let panel = InstantPanel.open()
        panel.world.isVoiceOverOn.setValue(true)
        await panel.tap()
        #expect(panel.state.phase == .asking && panel.world.count("listen") == 1)
        panel.expectClosed()
        await panel.close()
    }

    @Test func aTapOverAQuestionAboutConsentOrTheMicrophoneOpensNothing() async {
        let panel = InstantPanel.open()
        panel.world.refused.setValue(["codex"])
        await panel.tap()
        if case .needsConsent = panel.state.phase {} else { Issue.record("\(panel.state.phase)") }
        panel.expectClosed()
        panel.world.refused.setValue([])
        panel.world.microphone.setValue(.denied)
        await panel.tap()
        #expect(panel.state.phase == .needsMicrophone(.denied) && panel.world.count("listen") == 0)
        panel.expectClosed()
        await panel.close()
    }

    @Test func aTapKeepsListeningAndAnotherEndsIt() async {
        let panel = InstantPanel.open()
        await panel.tap()
        #expect(panel.isListening && panel.world.count("listen") == 2)
        await panel.tap()
        #expect(panel.state.phase == .asking)
        panel.expectClosed()
        await panel.close()
    }

    enum End: CaseIterable, Sendable { case tap, button, lockScreen, closing }

    /// Whoever unlocks the Mac may not be the one who spoke.
    @Test(arguments: End.allCases) func whatWasBeingSaidIsDroppedAtTheEnd(end: End) async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.begin("What is")
        let speech = panel.world.speech.continuation
        switch end {
        case .tap: await panel.tap()
        case .button: await panel.store.send(.open(.endTapped))
        case .lockScreen: await panel.store.send(.voice(.interrupted))
        case .closing: await panel.store.send(.dismissTapped)
        }
        await panel.settle()
        panel.expectClosed()
        speech.yield(.finished("What is this?"))
        await panel.world.clock.advance(by: .seconds(100))
        await panel.settle()
        #expect(panel.world.requests.value.isEmpty && !panel.state.phase.isWaitingForReply)
        panel.expectClosed()
        await panel.close()
    }

    @Test func silenceEndsIt() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.world.clock.advance(by: Feature.openIdleLimit - .seconds(1))
        await panel.settle()
        #expect(panel.isListening)
        await panel.world.clock.advance(by: .seconds(1))
        await panel.settle()
        panel.expectClosed()
        await panel.close()
    }

    @Test func theSilenceIsCountedFromTheLastSentence() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.world.clock.advance(by: .seconds(100))
        await panel.say("What is this?")
        await panel.until("the answer") { panel.state.turns.count == 1 }
        await panel.settle()
        await panel.world.clock.advance(by: .seconds(100))
        await panel.settle()
        #expect(panel.isListening)
        await panel.world.clock.advance(by: Feature.openIdleLimit - .seconds(100))
        await panel.settle()
        panel.expectClosed()
        await panel.close()
    }

    /// The recognizer can report a space before the first word, or without any.
    @Test func aBlankIsNoSpeech() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.begin(" ")
        await panel.world.clock.advance(by: Feature.openIdleLimit)
        await panel.settle()
        panel.expectClosed()
        await panel.close()
    }

    @Test func holdingTheShortcutIsNoSilence() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.world.clock.advance(by: Feature.openIdleLimit - .milliseconds(100))
        await panel.hold("What is this?")
        await panel.until("the answer") { panel.state.turns.count == 1 }
        await panel.settle()
        #expect(panel.isListening)
        await panel.close()
    }

    /// The end of a sentence reads which app is in front, which takes a moment.
    @Test func wordsOfAnEarlierSessionAreNotUsedInTheNext() async {
        let panel = InstantPanel.open()
        let gate = panel.world.hold(.front)
        await panel.tap()
        await panel.say("What is this?")
        #expect(panel.world.has("front"))
        await panel.tap()
        await panel.tap()
        gate.open()
        await panel.settle()
        #expect(panel.isListening && panel.world.requests.value.isEmpty && panel.state.phase == .asking)
        await panel.close()
    }

    // MARK: Sentences

    @Test func twoSentencesAreTwoQuestions() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the first answer") { panel.state.turns.count == 1 }
        await panel.settle()
        #expect(panel.isListening)
        await panel.say("And why?")
        await panel.until("the second answer") { panel.state.turns.map(\.question) == ["What is this?", "And why?"] }
        #expect(panel.world.requests.value.count == 2)
        await panel.close()
    }

    @Test func aShorterPauseEndsNoSentence() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.begin("What")
        await panel.world.clock.advance(by: Feature.sentencePause - .milliseconds(100))
        await panel.begin("What is")
        await panel.world.clock.advance(by: Feature.sentencePause - .milliseconds(100))
        await panel.settle()
        #expect(panel.world.count("finish") == 0 && panel.state.open?.transcript == "What is")
        await panel.world.clock.advance(by: .milliseconds(100))
        await panel.settle()
        #expect(panel.world.finished.value == [.open] && panel.state.open?.stage == .finishing)
        await panel.close()
    }

    /// The recognizer would lose the beginning of anything much longer.
    @Test func aSentenceWithoutAPauseEndsAtTheLimit() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.begin("Word 0")
        for second in 1..<Int(Feature.sentenceLimit / .seconds(1)) {
            await panel.world.clock.advance(by: .seconds(1))
            panel.world.speech.continuation.yield(.partial("Word \(second)"))
            await panel.until("word \(second)") { panel.state.open?.transcript == "Word \(second)" }
        }
        #expect(panel.world.count("finish") == 0 && panel.state.open?.stage == .listening)
        await panel.world.clock.advance(by: .seconds(1))
        await panel.settle()
        #expect(panel.world.count("finish") == 1 && panel.state.open?.stage == .finishing)
        await panel.close()
    }

    @Test func noiseIsNoQuestion() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.say("um")
        #expect(panel.isListening && panel.state.phase == .asking && panel.world.requests.value.isEmpty)
        #expect(panel.state.open?.needsHand == false)
        await panel.close()
    }

    @Test func anotherQuestionReplacesTheOneThatIsBeingAnswered() async {
        let panel = InstantPanel.open()
        let gate = panel.world.hold(.capture)
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the capture") { panel.world.has("capture") }
        #expect(panel.state.phase == .thinking && panel.isListening)
        panel.world.gates.setValue([:])
        await panel.say("And why?")
        gate.open()
        await panel.until("the answer") { panel.state.phase == .answered("From the model") }
        await panel.settle()
        #expect(panel.state.turns.map(\.question) == ["And why?"] && panel.world.requests.value.count == 1)
        await panel.close()
    }

    // MARK: Stop

    @Test func stopWhileThinkingSendsNothing() async {
        let panel = InstantPanel.open()
        let gate = panel.world.hold(.capture)
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the capture") { panel.world.has("capture") }
        #expect(panel.state.phase == .thinking)
        await panel.say("Stop", pause: Feature.stopPause)
        #expect(panel.state.phase == .asking && panel.state.question.isEmpty)
        gate.open()
        await panel.settle()
        #expect(panel.world.requests.value.isEmpty && panel.state.turns.isEmpty && panel.isListening)
        await panel.close()
    }

    @Test func stopWhileAnsweringEndsTheReply() async {
        let panel = InstantPanel.open()
        panel.store.dependencies.screenGuideModel.stream = { [requests = panel.world.requests] request in
            requests.withValue { $0.append(request) }
            return .never
        }
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the request") { panel.world.requests.value.count == 1 }
        let request = panel.state.request
        await panel.store.send(.answerGrew(request, "It is"))
        #expect(panel.state.phase == .answering("It is"))
        await panel.say("Stop", pause: Feature.stopPause)
        #expect(panel.state.phase == .incomplete("It is", nil))
        await panel.store.send(.answerGrew(request, "It is a"))
        await panel.settle()
        #expect(panel.state.phase == .incomplete("It is", nil) && panel.world.requests.value.count == 1 && panel.isListening)
        await panel.close()
    }

    @Test func stopNeedsAShorterPauseAndEndsTheRun() async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        await panel.say("Stop", pause: Feature.stopPause)
        #expect(panel.state.act?.stage == .finished(.stopped) && panel.isListening)
        await panel.close()
    }

    // MARK: During a run

    @Test func aSentenceChangesTheRun() async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        #expect(panel.isListening && panel.state.act?.isHolding == false)
        await panel.begin("Make it blue")
        // A step now could be what the user is about to take back.
        #expect(panel.state.act?.isHolding == true)
        await panel.pause("Make it blue")
        #expect(panel.state.act?.messages == ["Make a note", "Make it blue"])
        #expect(panel.state.act?.isHolding == false && panel.isListening)
        await panel.close()
    }

    @Test func noiseLetsTheRunGoOn() async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        await panel.begin("um")
        #expect(panel.state.open?.transcript == "um" && panel.state.act?.isHolding == false)
        await panel.pause("um")
        #expect(panel.state.act?.messages == ["Make a note"] && panel.state.act?.isRunning == true)
        #expect(panel.state.act?.isHolding == false && panel.state.open?.needsHand == false && panel.isListening)
        await panel.close()
    }

    /// Words that turn out to be noise, or nothing at all, have held the run meanwhile.
    @Test(arguments: ["um", " "]) func whatComesToNothingLetsTheRunGoOn(words: String) async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        await panel.begin("Make")
        #expect(panel.state.act?.isHolding == true)
        await panel.pause(words)
        #expect(panel.state.act?.messages == ["Make a note"] && panel.state.act?.isHolding == false && panel.isListening)
        await panel.close()
    }

    @Test func wordsThatNeverArriveDoNotHoldTheRun() async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        await panel.begin("Make it")
        await panel.world.clock.advance(by: Feature.sentencePause)
        await panel.settle()
        #expect(panel.state.open?.stage == .finishing && panel.state.act?.isHolding == true)
        await panel.world.clock.advance(by: Feature.transcriptionTimeout)
        await panel.settle()
        #expect(panel.state.open?.failure == .recordingFailed && panel.world.recordings.value == 0)
        #expect(panel.state.act?.isHolding == false && panel.state.act?.isRunning == true)
        await panel.close()
    }

    @Test func endingItInTheMiddleOfASentenceLetsTheRunGoOn() async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        await panel.begin("Make it")
        #expect(panel.state.act?.isHolding == true)
        await panel.store.send(.open(.endTapped))
        await panel.settle()
        #expect(panel.state.act?.isHolding == false && panel.state.act?.isRunning == true)
        panel.expectClosed()
        await panel.close()
    }

    // MARK: Confirming

    @Test func aYesNeverConfirmsAStep() async {
        let panel = InstantPanel.open(change: Self.waitingRun)
        await panel.tap()
        await panel.world.clock.advance(by: Feature.armDelay)
        await panel.settle()
        // A click would count now.
        #expect(panel.state.act?.isArmed == true)
        await panel.say("Yes")
        #expect(panel.world.deeds.isEmpty && panel.state.open?.needsHand == true)
        #expect(panel.state.act?.messages == ["Make a note"] && panel.state.act?.isWaiting == true)
        await panel.close()
    }

    @Test func aHeldYesStillConfirmsAStep() async {
        let panel = InstantPanel.open(change: Self.waitingRun)
        await panel.tap()
        await panel.world.clock.advance(by: Feature.armDelay)
        await panel.settle()
        #expect(panel.state.act?.isArmed == true)
        await panel.hold("Yes") { #expect(panel.state.open?.stage == .idle && panel.world.recordings.value == 1) }
        await panel.until("the step") { panel.world.deeds == ["perform Everything"] }
        await panel.settle()
        #expect(panel.isListening && panel.state.act?.messages == ["Make a note"])
        await panel.close()
    }

    @Test func quittingAnAppStillAsks() async {
        let panel = InstantPanel.open()
        panel.world.skipsConfirming.setValue(true)
        await panel.tap()
        await panel.say("Quit Safari")
        await panel.until("the question") { panel.state.app?.isWaiting == true }
        await panel.world.clock.advance(by: Feature.armDelay)
        await panel.settle()
        #expect(panel.state.app?.isArmed == true)
        await panel.say("Yes")
        #expect(panel.world.deeds.isEmpty && panel.state.open?.needsHand == true && panel.state.app?.isWaiting == true)
        await panel.store.send(.app(.confirmTapped))
        await panel.until("the click") { panel.world.deeds == ["quit safari"] }
        await panel.close()
    }

    /// The model's answer can name the app as well.
    @Test func quittingAnAppAfterAnAnswerStillAsks() async {
        let panel = InstantPanel.open()
        panel.world.skipsConfirming.setValue(true)
        panel.world.reply.setValue(#"{"answer":"OK","app":{"action":"quit","name":"Safari"}}"#)
        await panel.tap()
        await panel.say("Can you quit Safari?")
        await panel.until("the question") { panel.state.app?.isWaiting == true }
        #expect(panel.world.deeds.isEmpty && panel.world.requests.value.count == 1)
        await panel.close()
    }

    /// What was typed came from the user, also while the microphone is open.
    @Test func aTypedCommandAfterASpokenOneFollowsTheSetting() async {
        let panel = InstantPanel.open()
        panel.world.skipsConfirming.setValue(true)
        await panel.tap()
        await panel.say("Quit Safari")
        await panel.until("the question") { panel.state.app?.isWaiting == true }
        await panel.store.send(.askAgainTapped)
        await panel.submit("Quit Safari")
        await panel.until("the quitting") { panel.world.deeds == ["quit safari"] }
        await panel.close()
    }

    /// The user has let ordinary steps run without asking.
    @Test func whereStepsRunWithoutAskingSoDoesTheRun() async {
        let panel = InstantPanel.open()
        panel.world.skipsConfirming.setValue(true)
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true}"#)
        await panel.tap()
        await panel.say("Make a note about this")
        await panel.until("the offer") { panel.state.act?.stage == .offered }
        await panel.settle()
        await panel.world.clock.advance(by: Feature.armDelay)
        await panel.until("the start") { panel.state.act?.isRunning == true }
        #expect(panel.state.act?.quitsByHand == true)
        await panel.close()
    }

    /// It was said before the run began, so it must not begin after all.
    @Test(arguments: ["Stop", "Hm", ""]) func aRunDoesNotStartOverWhatIsBeingSaid(words: String) async {
        let panel = InstantPanel.open()
        panel.world.skipsConfirming.setValue(true)
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true}"#)
        await panel.tap()
        await panel.say("Make a note about this")
        await panel.until("the offer") { panel.state.act?.stage == .offered }
        await panel.settle()
        await panel.begin("Stop")
        #expect(panel.state.act?.isTalkedOver == true)
        await panel.world.clock.advance(by: Feature.armDelay)
        await panel.settle()
        #expect(panel.state.act?.stage == .offered)
        await panel.store.send(.open(.heard(panel.state.open?.round ?? 0, words, nil)))
        await panel.settle()
        await panel.world.clock.advance(by: Feature.armDelay)
        await panel.settle()
        #expect(panel.state.act?.isRunning == (words != "Stop"))
        if words == "Stop" {
            #expect(panel.state.act?.isArmed == true)
            #expect(panel.state.act.map(ScreenGuideActReport.offerNoteKey) == "Screen Guide Act Offer Note")
        }
        await panel.close()
    }

    @Test func anOfferedRunWaitsForAClick() async {
        let panel = InstantPanel.open()
        panel.world.skipsConfirming.setValue(false)
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true}"#)
        await panel.tap()
        await panel.say("Make a note about this")
        await panel.until("the offer") { panel.state.act?.stage == .offered }
        await panel.world.clock.advance(by: .seconds(3))
        await panel.settle()
        #expect(panel.state.act?.stage == .offered && panel.state.act?.isArmed == true)
        await panel.say("Yes")
        #expect(panel.state.act?.stage == .offered && panel.state.open?.needsHand == true)
        #expect(panel.world.requests.value.count == 1)
        await panel.store.send(.act(.startTapped))
        #expect(panel.state.act?.isRunning == true)
        await panel.close()
    }

    /// Somebody in the room may have said it.
    @Test func whatTheOpenMicrophoneHeardMakesTheRunAskBeforeQuitting() async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        #expect(panel.state.act?.quitsByHand == false)
        await panel.hold("Make it blue")
        #expect(panel.state.act?.messages.count == 2 && panel.state.act?.quitsByHand == false)
        await panel.say("Then quit Safari")
        #expect(panel.state.act?.messages.count == 3 && panel.state.act?.quitsByHand == true)
        await panel.close()
    }

    @Test(arguments: [true, false]) func aRunTheOpenMicrophoneAskedForAsksBeforeQuitting(isOpen: Bool) async {
        let panel = InstantPanel.open()
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true}"#)
        await panel.tap()
        if isOpen { await panel.say("Tidy up and quit Safari") } else { await panel.hold("Tidy up and quit Safari") }
        await panel.until("the offer") { panel.state.act?.stage == .offered }
        #expect(panel.state.act?.quitsByHand == isOpen)
        await panel.close()
    }

    // MARK: Pausing

    @Test func nothingIsHeardWhileSkywalkSpeaks() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.begin("What")
        let speech = panel.world.speech.continuation
        panel.world.speechActivity.send(true)
        await panel.settle()
        #expect(panel.state.open?.stage == .idle && panel.state.open?.transcript == "" && panel.world.recordings.value == 0)
        speech.yield(.finished("What Skywalk said"))
        await panel.world.clock.advance(by: Feature.sentencePause)
        await panel.settle()
        #expect(panel.world.requests.value.isEmpty)
        panel.world.speechActivity.send(false)
        await panel.settle()
        #expect(panel.isListening)
        await panel.close()
    }

    @Test func typingPausesIt() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.store.send(.binding(.set(\.question, "Wha")))
        await panel.settle()
        #expect(panel.state.open?.stage == .idle && panel.state.question == "Wha" && panel.world.recordings.value == 0)
        await panel.store.send(.binding(.set(\.question, "")))
        await panel.settle()
        #expect(panel.isListening)
        await panel.close()
    }

    @Test func typingToARunPausesIt() async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        await panel.store.send(.interjection(.typing(true)))
        await panel.settle()
        // The run is still held: the user is typing.
        #expect(panel.state.open?.stage == .idle && panel.world.recordings.value == 0 && panel.state.act?.isHolding == true)
        await panel.store.send(.interjection(.typing(false)))
        await panel.settle()
        #expect(panel.isListening && panel.state.act?.isHolding == false)
        await panel.close()
    }

    @Test func holdingTheShortcutPausesItAndItComesBack() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.begin("Half a")
        await panel.hold("What is this?") {
            #expect(panel.state.open?.stage == .idle && panel.state.open?.transcript == "" && panel.state.phase.isListening)
            // Never two at once.
            #expect(panel.world.recordings.value == 1)
        }
        await panel.until("the answer") { panel.state.phase == .answered("From the model") }
        await panel.settle()
        #expect(panel.isListening && panel.state.turns.map(\.question) == ["What is this?"])
        await panel.say("And why?")
        await panel.until("the second answer") { panel.state.turns.map(\.question) == ["What is this?", "And why?"] }
        await panel.close()
    }

    /// The text may be a question still to be sent, so it stays, and the panel shows that the microphone waits.
    @Test func aTapOverTextInTheFieldBeginsPaused() async {
        let panel = InstantPanel.open()
        await panel.store.send(.binding(.set(\.question, "Wha")))
        await panel.tap()
        #expect(panel.state.open?.stage == .idle && panel.state.question == "Wha" && panel.world.recordings.value == 0)
        await panel.store.send(.binding(.set(\.question, "")))
        await panel.settle()
        #expect(panel.isListening)
        await panel.close()
    }

    // MARK: Failures

    /// The panel shows the download in place of the question, which must not go on unseen.
    @Test func aMissingLanguageDropsTheQuestionUnderWay() async {
        let panel = InstantPanel.open()
        let gate = panel.world.hold(.capture)
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the capture") { panel.world.has("capture") }
        let locale = ScreenGuideSpeechLocale(identifier: "de-DE", engine: .speech)
        panel.world.readiness.setValue(.needsDownload(locale))
        panel.world.speechActivity.send(true)
        await panel.settle()
        panel.world.speechActivity.send(false)
        await panel.until("the download") { panel.state.phase == .needsSpeechDownload(locale) }
        gate.open()
        await panel.settle()
        #expect(panel.world.requests.value.isEmpty)
        panel.expectClosed()
        await panel.close()
    }

    @Test func resultsOfAnEarlierRecordingAreIgnored() async throws {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the answer") { panel.state.turns.count == 1 }
        await panel.settle()
        let now = try #require(panel.state.open)
        let old = now.round - 1
        #expect(panel.isListening && old >= 1)
        for action in [
            Feature.OpenAction.heard(old, "And why?", nil), .failed(old, .recordingFailed), .paused(old), .event(old, .partial("And")),
            .ready(old, .unsupported),
        ] {
            await panel.store.send(.open(action))
            await panel.settle()
            #expect(panel.state.open == now, "\(action)")
        }
        #expect(panel.isListening && panel.world.requests.value.count == 1 && panel.world.count("finish") == 1)
        #expect(panel.state.phase == .answered("From the model"))
        await panel.close()
    }

    @Test func anotherMicrophoneIsUsedAtOnce() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.begin("What")
        panel.world.speech.continuation.finish(throwing: ScreenGuideVoiceFailure.deviceChanged)
        await panel.until("the next recording") { panel.world.count("listen") == 3 }
        await panel.settle()
        #expect(panel.isListening && panel.state.open?.failure == nil && panel.state.open?.transcript == "")
        await panel.say("What is this?")
        await panel.until("the answer") { panel.state.turns.map(\.question) == ["What is this?"] }
        await panel.close()
    }

    @Test(arguments: [ScreenGuideVoiceFailure.noInput, .microphoneMuted, .recordingFailed])
    func otherFailuresAreShownAndNotTriedAgain(failure: ScreenGuideVoiceFailure) async {
        let panel = InstantPanel.open()
        await panel.tap()
        panel.world.speech.continuation.finish(throwing: failure)
        await panel.until("the failure") { panel.state.open?.failure == failure }
        await panel.world.clock.advance(by: .seconds(5))
        await panel.settle()
        #expect(panel.state.open?.stage == .idle && panel.state.open?.failure == failure)
        #expect(panel.world.count("listen") == 2 && panel.world.recordings.value == 0 && panel.state.phase == .asking)
        await panel.tap()
        panel.expectClosed()
        await panel.close()
    }
}
