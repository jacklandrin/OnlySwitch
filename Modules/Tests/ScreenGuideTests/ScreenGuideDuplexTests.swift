import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Talking over Skywalk, where its own voice is not heard.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideDuplexTests {
    private typealias Feature = ScreenGuideFeature

    /// It reads an answer that goes on until it is cancelled.
    private func speaking(isDuplex: Bool = true, change: (inout Feature.State) -> Void = { _ in }) async -> (InstantPanel, silenced: LockIsolated<Int>) {
        let panel = InstantPanel.open(change: change)
        let silenced = LockIsolated(0)
        panel.world.speaks.setValue(true)
        panel.world.duplex.send(isDuplex)
        panel.store.dependencies.screenGuideSpeaker.read = { _, _ in
            try? await Task.never()
            silenced.withValue { $0 += 1 }
        }
        await panel.tap()
        await panel.say("what is this")
        await panel.until("the answer") { panel.state.phase.answer != nil }
        panel.world.speechActivity.send(true)
        await panel.settle()
        return (panel, silenced)
    }

    @Test func wordsSilenceItAndAreTheNextQuestion() async {
        let (panel, silenced) = await speaking()
        #expect(panel.isListening && silenced.value == 0)
        await panel.begin("and what is that")
        await panel.until("silence") { silenced.value == 1 }
        // The answer stays until the sentence is complete.
        #expect(panel.state.phase.answer != nil)
        await panel.pause("and what is that over there")
        await panel.until("the second question") { panel.world.requests.value.count == 2 }
        #expect(panel.world.requests.value.last?.prompt.contains("and what is that over there") == true)
        await panel.close()
    }

    @Test(arguments: ["yes", "um"]) func aSignOfListeningDoesNotSilenceIt(words: String) async {
        let (panel, silenced) = await speaking()
        await panel.say(words)
        #expect(silenced.value == 0 && panel.world.requests.value.count == 1 && panel.state.act == nil)
        await panel.close()
    }

    @Test func stopSilencesItAndAsksNothing() async {
        let (panel, silenced) = await speaking()
        await panel.say("stop", pause: Feature.stopPause)
        await panel.until("silence") { silenced.value == 1 }
        #expect(panel.world.requests.value.count == 1)
        await panel.close()
    }

    @Test func withoutItTheMicrophonePausesMeanwhile() async {
        let (panel, silenced) = await speaking(isDuplex: false)
        #expect(panel.state.open?.stage == .idle && panel.world.recordings.value == 0 && silenced.value == 0)
        await panel.close()
    }

    /// Its own voice came through, or the headphones were taken off.
    @Test func whatWasHeardIsDroppedWhenItIsNoLongerSafe() async {
        let (panel, _) = await speaking()
        await panel.begin("click the stop")
        panel.world.duplex.send(false)
        await panel.settle()
        #expect(panel.state.open?.stage == .idle && panel.state.open?.transcript.isEmpty == true && panel.world.recordings.value == 0)
        panel.world.speechActivity.send(false)
        await panel.settle()
        #expect(panel.isListening && panel.world.requests.value.count == 1)
        await panel.close()
    }

    /// All recordings of a session use the same microphone, so the first one waits for it.
    @Test func nothingIsRecordedBeforeTheMicrophoneIsReady() async {
        let panel = InstantPanel.open()
        let (stream, ready) = AsyncStream.makeStream(of: Bool.self)
        panel.store.dependencies.screenGuideVoice.duplex = { stream }
        await panel.tap()
        #expect(panel.state.open?.stage == .idle && panel.world.recordings.value == 0)
        ready.yield(false)
        await panel.settle()
        #expect(panel.isListening)
        await panel.close()
    }

    @Test func aMicrophoneThatIsNeverReadyIsNotWaitedFor() async {
        let panel = InstantPanel.open()
        let (stream, ready) = AsyncStream.makeStream(of: Bool.self)
        panel.store.dependencies.screenGuideVoice.duplex = { stream }
        await panel.tap()
        await panel.world.clock.advance(by: Feature.preparationLimit)
        await panel.settle()
        #expect(panel.isListening && panel.state.open?.isDuplex == false)
        // Too late, because the recording uses another one.
        ready.yield(true)
        await panel.settle()
        #expect(panel.isListening && panel.state.open?.isDuplex == false)
        await panel.close()
    }

    /// What is said while the user types belongs to nothing.
    @Test func aPauseLetsNothingBeKept() async {
        let panel = InstantPanel.open()
        await panel.tap()
        #expect(panel.world.count("pause") == 0)
        await panel.store.send(.binding(.set(\.question, "Wha")))
        await panel.settle()
        #expect(panel.world.count("pause") == 1)
        await panel.store.send(.binding(.set(\.question, "")))
        await panel.settle()
        #expect(panel.isListening && panel.world.count("pause") == 1)
        await panel.close()
    }

    /// The model goes on writing the answer that was talked over.
    @Test func whatComesTooLateChangesNothing() async {
        let panel = InstantPanel.open()
        let requests = panel.world.requests
        let (old, late) = AsyncThrowingStream.makeStream(of: ScreenGuideModelEvent.self)
        let read = LockIsolated<[String]>([])
        panel.world.speaks.setValue(true)
        panel.world.duplex.send(true)
        panel.store.dependencies.screenGuideSpeaker.read = { _, sentences in
            for await sentence in sentences { read.withValue { $0.append(sentence) } }
        }
        panel.store.dependencies.screenGuideModel.stream = { request in
            requests.withValue { $0.append(request) }
            return requests.value.count == 1 ? old : answering { _ in #"{"answer":"The second."}"# }(request)
        }
        await panel.tap()
        await panel.say("what is this")
        await panel.until("the first request") { requests.value.count == 1 }
        let first = panel.state.request
        late.yield(.text(#"{"answer":"The first. "#))
        panel.world.speechActivity.send(true)
        await panel.settle()
        await panel.say("and what is that")
        panel.world.speechActivity.send(false)
        await panel.until("the second answer") { panel.state.phase == .answered("The second.") }
        let readSoFar = read.value
        late.yield(.text(#"It is late.","act":true}"#))
        late.finish()
        await panel.store.send(.answerGrew(first, "The first. It is late."))
        await panel.settle()
        #expect(panel.state.phase == .answered("The second.") && panel.state.act == nil && read.value == readSoFar)
        #expect(!read.value.contains { $0.contains("late") } && requests.value.count == 2)
        await panel.close()
    }

    /// Also while Skywalk tells what it is about to do.
    @Test func aYesOverItsVoiceConfirmsNoStepAndASentenceReachesTheRun() async {
        let panel = InstantPanel.open { state in
            InstantPanel.run(&state)
            state.act?.stage = .confirming(
                ScreenGuideStep(generation: 1, elementID: 1, operation: .press, facts: ActFixture.button("Everything")), []
            )
            state.act?.last = .init(observation: InstantWorld.page, unchanged: 0)
            state.act?.isArmed = true
        }
        panel.world.duplex.send(true)
        await panel.tap()
        panel.world.speechActivity.send(true)
        await panel.settle()
        #expect(panel.isListening)
        await panel.say("yes")
        #expect(panel.world.steps.value.isEmpty && panel.state.open?.needsHand == true)
        await panel.say("use the other window instead")
        #expect(panel.state.act?.messages.contains("use the other window instead") == true && panel.world.steps.value.isEmpty)
        await panel.close()
    }
}
