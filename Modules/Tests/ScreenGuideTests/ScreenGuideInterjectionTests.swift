import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Speaking and typing to a run that is under way.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideInterjectionTests {
    private typealias Feature = ScreenGuideFeature
    private nonisolated static let locale = ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)
    private nonisolated static let answer = ScreenGuideFeature.Phase.answered("I can do that.")
    private nonisolated static let turn = ScreenGuideTurn(question: "Make a note", answer: "I can do that.", destinationID: "claude")

    /// The run waits for its model.
    private func makePanel(_ world: InstantWorld = InstantWorld()) -> InstantPanel {
        world.readiness.setValue(.ready(Self.locale))
        world.speaks.setValue(false)
        return InstantPanel(world, turns: [Self.turn]) { state in
            state.phase = Self.answer
            var act = ScreenGuideActFeature.State(context: ActFixture.context, goal: "Make a note", isUnattended: true)
            act.run = UUID(0)
            act.stage = .looking
            act.generation = 1
            state.act = act
            state.interjection = ScreenGuideInterjection()
        }
    }

    private func press(_ panel: InstantPanel) async {
        await panel.store.send(.voice(.pressed(InstantWorld.safari)))
        await panel.settle()
    }

    /// Pressed, held for long enough, and recording.
    private func speak(_ panel: InstantPanel, _ words: String) async {
        await press(panel)
        panel.world.speech.continuation.yield(.started)
        panel.world.speech.continuation.yield(.partial(words))
        await panel.settle()
        await panel.world.clock.advance(by: Feature.minimumHold)
        await panel.settle()
    }

    private func isUntouched(_ panel: InstantPanel) -> Bool {
        panel.state.phase == Self.answer && panel.state.context == ActFixture.context && panel.state.turns == [Self.turn]
            && panel.state.act != nil && panel.state.kept == nil
    }

    // MARK: Speaking

    @Test func theTalkKeySpeaksToTheRun() async {
        let panel = makePanel()
        await press(panel)
        #expect(isUntouched(panel) && panel.state.act?.isHolding == true)
        #expect(panel.state.interjection?.listening == ScreenGuideListening())
        panel.world.speech.continuation.yield(.started)
        panel.world.speech.continuation.yield(.partial("Make it"))
        await panel.settle()
        #expect(panel.state.interjection?.listening == ScreenGuideListening(isRecording: true, transcript: "Make it"))
        // Repeats of the key.
        await press(panel)
        #expect(panel.world.count("listen") == 1)
        await panel.world.clock.advance(by: Feature.minimumHold)
        await panel.settle()
        await panel.store.send(.voice(.released))
        await panel.settle()
        // Still held: a step now could be what the user is about to take back.
        #expect(panel.state.interjection?.isTranscribing == true && panel.state.act?.isHolding == true && panel.world.count("finish") == 1)
        panel.world.speech.continuation.yield(.finished(" Make it blue "))
        await panel.until("the message") { panel.state.act?.messages == ["Make a note", "Make it blue"] }
        await panel.until("the next look") { !panel.world.requests.value.isEmpty }
        #expect(panel.state.act?.isHolding == false && panel.state.interjection == ScreenGuideInterjection())
        #expect(isUntouched(panel) && panel.state.question.isEmpty)
        #expect(panel.world.requests.value.first?.prompt.contains("2. Make it blue") == true)
        await panel.close()
    }

    @Test func aSlipOnlyEndsTheHolding() async {
        let panel = makePanel()
        await press(panel)
        #expect(panel.state.act?.isHolding == true)
        await panel.world.clock.advance(by: .milliseconds(200))
        await panel.store.send(.voice(.released))
        await panel.settle()
        #expect(panel.state.act?.isHolding == false && panel.state.interjection?.listening == nil)
        await panel.store.send(.voice(.event(.finished("late"))))
        await panel.settle()
        #expect(isUntouched(panel) && panel.state.act?.messages == ["Make a note"] && panel.state.act?.isRunning == true)
        #expect(panel.world.count("finish") == 0 && panel.world.requests.value.isEmpty)
        await panel.close()
    }

    @Test func sayingNothingOnlyEndsTheHolding() async {
        let panel = makePanel()
        await speak(panel, "")
        await panel.store.send(.voice(.released))
        #expect(panel.state.interjection?.isTranscribing == true)
        panel.world.speech.continuation.yield(.finished(" "))
        await panel.settle()
        #expect(panel.state.act?.isHolding == false && panel.state.interjection?.isTranscribing == false)
        #expect(isUntouched(panel) && panel.state.act?.messages == ["Make a note"] && panel.world.requests.value.isEmpty)
        await panel.close()
    }

    @Test func withoutAMicrophoneTheRunGoesOn() async {
        let panel = makePanel()
        panel.world.microphone.setValue(.denied)
        await press(panel)
        #expect(isUntouched(panel) && panel.state.interjection?.failure != nil && panel.state.interjection?.listening == nil)
        #expect(panel.state.act?.isHolding == false && panel.state.act?.isRunning == true && panel.world.count("listen") == 0)
        await panel.close()
    }

    @Test func aRecordingThatFailsIsToldAndTheRunGoesOn() async {
        let panel = makePanel()
        await speak(panel, "Make")
        panel.world.speech.continuation.finish(throwing: ScreenGuideVoiceFailure.deviceChanged)
        await panel.until("the failure") { panel.state.interjection?.failure == .deviceChanged }
        #expect(isUntouched(panel) && panel.state.act?.isHolding == false && panel.state.act?.isRunning == true)
        await panel.close()
    }

    @Test func wordsThatNeverArriveDoNotHoldTheRun() async {
        let panel = makePanel()
        await speak(panel, "Make")
        await panel.store.send(.voice(.released))
        await panel.settle()
        await panel.world.clock.advance(by: Feature.transcriptionTimeout)
        await panel.until("the failure") { panel.state.interjection?.failure == .recordingFailed }
        #expect(panel.state.interjection?.isTranscribing == false && panel.state.act?.isHolding == false && isUntouched(panel))
        await panel.close()
    }

    /// The words of a long message arrive after the waiting time that began with the key.
    @Test func aLongMessageIsWaitedFor() async {
        let panel = makePanel()
        await speak(panel, "Make")
        await panel.world.clock.advance(by: ScreenGuideActFeature.holdingLimit - .seconds(2))
        await panel.settle()
        // Unless the longest recording has ended by itself.
        if panel.state.isTalkKeyDown { await panel.store.send(.voice(.released)) }
        await panel.settle()
        await panel.world.clock.advance(by: .seconds(5))
        await panel.settle()
        #expect(panel.state.interjection?.isTranscribing == true && panel.state.act?.isHolding == true)
        await panel.close()
    }

    @Test func halfAMessageIsKeptWhenTheRunEnds() async {
        let panel = makePanel()
        await panel.store.send(.interjection(.typing(true)))
        await panel.store.send(.interjection(.textChanged("Make it")))
        await panel.store.send(.act(.stopTapped))
        await panel.settle()
        #expect(panel.state.interjection == nil && panel.state.question == "Make it")
        await panel.close()
    }

    // MARK: The run ends meanwhile

    @Test(arguments: [true, false])
    func whatIsBeingSaidBecomesAQuestionWhenTheRunEnds(isStillSpeaking: Bool) async {
        let panel = makePanel()
        await speak(panel, "What")
        if !isStillSpeaking { await panel.store.send(.voice(.released)) }
        await panel.store.send(.act(.interrupted(.blocked(.leftApp))))
        await panel.settle()
        #expect(panel.state.interjection == nil)
        #expect(panel.state.phase == (isStillSpeaking ? .listening(.init(isRecording: true, transcript: "What")) : .transcribing("What")))
        if isStillSpeaking { await panel.store.send(.voice(.released)) }
        await panel.settle()
        panel.world.speech.continuation.yield(.finished("What is this"))
        await panel.until("the answer") { panel.state.phase == .answered("From the model") }
        #expect(panel.state.question == "What is this" && panel.world.requests.value.count == 1 && panel.world.count("listen") == 1)
        #expect(panel.world.requests.value.first?.prompt.contains("Question: What is this") == true)
        await panel.close()
    }

    @Test func aSlipWhileTheRunEndsLeavesItsReport() async {
        let panel = makePanel()
        await press(panel)
        await panel.store.send(.act(.stopTapped))
        await panel.settle()
        #expect(panel.state.phase.isListening)
        await panel.store.send(.voice(.released))
        await panel.settle()
        #expect(panel.state.phase == Self.answer && panel.state.act?.stage == .finished(.stopped))
        #expect(panel.world.requests.value.isEmpty)
        await panel.close()
    }

    /// Whoever unlocks the Mac may not be the one who spoke.
    @Test(arguments: [true, false])
    func lockingDiscardsWhatIsBeingSaid(isStillSpeaking: Bool) async {
        let panel = makePanel()
        await speak(panel, "Make it")
        #expect(panel.state.act?.isHolding == true)
        if !isStillSpeaking { await panel.store.send(.voice(.released)) }
        await panel.store.send(.voice(.interrupted))
        await panel.settle()
        #expect(panel.state.act?.isRunning != true && panel.state.interjection == nil && !panel.state.isTalkKeyDown)
        await panel.store.send(.voice(.released))
        await panel.store.send(.voice(.event(.finished("Make it blue"))))
        await panel.world.clock.advance(by: .seconds(100))
        await panel.settle()
        #expect(panel.world.requests.value.isEmpty && !panel.state.phase.isWaitingForReply && !panel.state.phase.isListening)
        await panel.close()
    }

    // MARK: Typing

    @Test func typingHoldsTheRunAndSendGivesTheKeyboardBack() async {
        let panel = makePanel()
        #expect(!panel.state.takesKeyboard)
        await panel.store.send(.interjection(.typing(true)))
        await panel.settle()
        #expect(panel.state.takesKeyboard && panel.state.interjection?.isTyping == true && panel.state.act?.isHolding == true)
        await panel.store.send(.interjection(.textChanged("Make it blue")))
        #expect(panel.state.interjection?.text == "Make it blue")
        await panel.store.send(.interjection(.sendTapped))
        await panel.until("the message") { panel.state.act?.messages.last == "Make it blue" }
        #expect(panel.state.interjection == ScreenGuideInterjection() && !panel.state.takesKeyboard && panel.state.act?.isHolding == false)
        #expect(isUntouched(panel))
        await panel.close()
    }

    @Test func leavingTheFieldSendsNothing() async {
        let panel = makePanel()
        await panel.store.send(.interjection(.typing(true)))
        await panel.store.send(.interjection(.textChanged("Make it")))
        await panel.settle()
        #expect(panel.state.act?.isHolding == true)
        await panel.store.send(.interjection(.typing(false)))
        await panel.settle()
        #expect(panel.state.act?.isHolding == false && !panel.state.takesKeyboard && panel.state.act?.messages == ["Make a note"])
        await panel.close()
    }

    @Test func anEmptyFieldSendsNothing() async {
        let panel = makePanel()
        await panel.store.send(.interjection(.typing(true)))
        await panel.store.send(.interjection(.textChanged("  ")))
        await panel.settle()
        #expect(panel.state.interjection?.text == "  ")
        await panel.store.send(.interjection(.sendTapped))
        await panel.settle()
        #expect(panel.state.act?.messages == ["Make a note"] && panel.world.requests.value.isEmpty && panel.state.act?.isRunning == true)
        await panel.close()
    }

    @Test func escapeWhileTypingStopsTheRun() async {
        let panel = makePanel()
        await panel.store.send(.interjection(.typing(true)))
        #expect(panel.state.takesKeyboard && panel.state.interjection?.isTyping == true)
        await panel.store.send(.dismissTapped)
        await panel.settle()
        #expect(panel.state.act?.stage == .finished(.stopped) && panel.state.interjection == nil && panel.state.context != nil)
        await panel.close()
    }

    @Test func otherwiseThePanelHasTheKeyboardAsBefore() {
        var state = ScreenGuideFeature.State()
        #expect(state.takesKeyboard)
        state.teach = ScreenGuideTeachFeature.State(goal: "Q")
        #expect(state.takesKeyboard)
    }
}
