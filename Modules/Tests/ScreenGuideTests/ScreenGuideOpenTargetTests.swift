import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// A session belongs to one model at one place, and nothing goes anywhere else.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideOpenTargetTests {
    private typealias Feature = ScreenGuideFeature

    /// What makes the target one the user did not start with.
    enum Change: CaseIterable, Sendable {
        case host, model, consent

        func apply(to world: InstantWorld) {
            switch self {
            case .host: world.move("codex", to: "codex|elsewhere")
            case .model: world.select(ScreenGuideModelChoice(provider: "codex", model: "another"))
            case .consent: world.refused.setValue(["codex"])
            }
        }
    }

    @Test func sessionTargetRequiresMatchingProviderModelAndHost() {
        let choice = ScreenGuideModelChoice(provider: "ollama", model: "vision")
        let target = ScreenGuideSessionTarget(choice: choice, destinationID: "ollama|localhost")
        #expect(target.accepts(choice, "ollama|localhost", consent: true))
        #expect(!target.accepts(choice, "ollama|remote", consent: true))
        #expect(!target.accepts(choice, "ollama|localhost", consent: false))
        // Named, because `#expect` gets `.init` as an argument wrong.
        let other = ScreenGuideModelChoice(provider: "ollama", model: "other")
        #expect(!target.accepts(other, "ollama|localhost", consent: true))
        #expect(!target.accepts(nil, "ollama|localhost", consent: true) && !target.accepts(choice, nil, consent: true))
        #expect(!ScreenGuideSessionTarget.supports("openai") && !ScreenGuideSessionTarget.supports("claude"))
        #expect(ScreenGuideSessionTarget.supports("codex") && ScreenGuideSessionTarget.supports("ollama"))
        let unsupported = ScreenGuideSessionTarget(choice: ModelFixture.luna, destinationID: "openai")
        #expect(!unsupported.accepts(ModelFixture.luna, "openai", consent: true))
    }

    // MARK: Opening

    @Test(arguments: [ModelFixture.haiku, ModelFixture.luna, ModelFixture.gemini])
    func anotherProviderOpensNothing(model: ScreenGuideModelChoice) async {
        let panel = InstantPanel.open(model: model)
        await panel.tap()
        #expect(panel.state.openNotice == .modelUnsupported && panel.state.phase == .asking)
        #expect(panel.world.count("listen") == 1)
        panel.expectClosed()
        await panel.close()
    }

    @Test(arguments: [ModelFixture.codex, ModelFixture.llava])
    func theSessionIsBoundToTheSelectedModel(model: ScreenGuideModelChoice) async {
        let panel = InstantPanel.open(model: model)
        await panel.tap()
        #expect(panel.isListening && panel.state.openNotice == nil)
        #expect(panel.state.open?.target == ScreenGuideSessionTarget(choice: model, destinationID: model.provider))
        await panel.close()
    }

    @Test func anotherProviderForOperatingAppsOpensNothing() async {
        let panel = InstantPanel.open()
        panel.world.actModel.setValue(ModelFixture.luna)
        await panel.tap()
        #expect(panel.state.openNotice == .actModelUnsupported)
        panel.expectClosed()
        await panel.close()
    }

    @Test func theModelForOperatingAppsDoesNotMatterWhileThatIsOff() async {
        let panel = InstantPanel.open()
        panel.world.actModel.setValue(ModelFixture.luna)
        panel.world.allowsAct.setValue(false)
        await panel.tap()
        #expect(panel.isListening && panel.state.openNotice == nil)
        await panel.close()
    }

    @Test func aSupportedModelForOperatingAppsIsFine() async {
        let panel = InstantPanel.open()
        panel.world.actModel.setValue(ModelFixture.llava)
        await panel.tap()
        #expect(panel.isListening && panel.state.openNotice == nil)
        await panel.close()
    }

    /// The setting changes nothing for the others.
    @Test func holdingAndTypingKeepEveryProvider() async {
        let panel = InstantPanel.open(model: ModelFixture.haiku)
        await panel.hold("What is this?")
        await panel.until("the answer") { panel.state.turns.count == 1 }
        await panel.store.send(.askAgainTapped)
        await panel.submit("And why?")
        await panel.until("the second answer") { panel.state.turns.count == 2 }
        #expect(panel.world.requests.value.count == 2 && panel.state.openNotice == nil)
        #expect(panel.world.requests.value.allSatisfy { $0.model == nil && $0.destinationID == nil })
        panel.expectClosed()
        await panel.close()
    }

    enum Next: CaseIterable, Sendable { case press, question, closing }

    @Test(arguments: Next.allCases) func theNoticeGoesWithWhatTheUserDoesNext(next: Next) async {
        let panel = InstantPanel.open(model: ModelFixture.haiku)
        await panel.tap()
        #expect(panel.state.openNotice == .modelUnsupported)
        switch next {
        case .press: await panel.store.send(.voice(.pressed(InstantWorld.safari)))
        case .question: await panel.submit("What is this?")
        case .closing: await panel.store.send(.dismissTapped)
        }
        #expect(panel.state.openNotice == nil)
        await panel.close()
    }

    // MARK: Asking

    @Test func aQuestionIsPinnedToItsTarget() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the answer") { panel.state.turns.count == 1 }
        let requests = panel.world.requests.value
        #expect(requests.count == 1 && requests.first?.model == ModelFixture.codex && requests.first?.destinationID == "codex")
        await panel.close()
    }

    /// Only what the open microphone heard is pinned.
    @Test func aHeldQuestionInASessionIsAskedAsAlways() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.hold("What is this?")
        await panel.until("the answer") { panel.state.turns.count == 1 }
        #expect(panel.world.requests.value.map(\.model) == [nil] && panel.world.requests.value.map(\.destinationID) == [nil])
        await panel.close()
    }

    /// Nobody has told the session, so it has to look for itself right before sending.
    @Test(arguments: Change.allCases) func aChangeDuringTheCaptureSendsNothing(change: Change) async {
        let panel = InstantPanel.open()
        let gate = panel.world.hold(.capture)
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the capture") { panel.world.has("capture") }
        change.apply(to: panel.world)
        gate.open()
        await panel.until("the end of the session") { panel.state.open == nil }
        await panel.settle()
        #expect(panel.world.requests.value.isEmpty && panel.state.turns.isEmpty && !panel.state.phase.isWaitingForReply)
        #expect(panel.state.openNotice == .modelChanged)
        panel.expectClosed()
        await panel.close()
    }

    /// Turned off means that nothing it heard is sent any more.
    @Test func turningTheSettingOffDuringTheCaptureSendsNothing() async {
        let panel = InstantPanel.open()
        let gate = panel.world.hold(.capture)
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the capture") { panel.world.has("capture") }
        panel.world.opens.setValue(false)
        gate.open()
        await panel.until("the end of the question") { panel.state.phase == .asking }
        await panel.settle()
        #expect(panel.world.requests.value.isEmpty && panel.state.question.isEmpty && panel.state.openNotice == nil)
        panel.expectClosed()
        await panel.close()
    }

    /// The notice says that a tap starts again, so the dropped question must not be in the way.
    @Test func aTapAfterADroppedQuestionListensAgain() async {
        let panel = InstantPanel.open()
        let gate = panel.world.hold(.capture)
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the capture") { panel.world.has("capture") }
        panel.world.select(ModelFixture.llava)
        gate.open()
        await panel.until("the end of the session") { panel.state.openNotice == .modelChanged }
        await panel.settle()
        await panel.tap()
        #expect(panel.isListening)
        await panel.close()
    }

    /// Nobody has told the session. What it hears then would go to the run's new model.
    @Test(arguments: [true, false]) func aSentenceAfterAChangeDoesNotReachTheRun(isTurnedOff: Bool) async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        await panel.begin("Make it blue")
        await panel.world.clock.advance(by: Feature.sentencePause)
        await panel.settle()
        if isTurnedOff { panel.world.opens.setValue(false) } else { Change.model.apply(to: panel.world) }
        panel.world.speech.continuation.yield(.finished("Make it blue"))
        await panel.settle()
        #expect(panel.state.act?.messages == ["Make a note"] && panel.state.act?.isHolding == false)
        #expect(panel.state.openNotice == (isTurnedOff ? nil : .modelChanged))
        panel.expectClosed()
        await panel.close()
    }

    /// Each next sentence would fail too. The failure itself tells why.
    @Test(arguments: [ScreenGuideFailure.visionUnsupported, .missingCredentials, .noModel])
    func aModelThatCannotAnswerEndsTheSession(failure: ScreenGuideFailure) async {
        let panel = InstantPanel.open()
        panel.world.failure.setValue(failure)
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the failure") { panel.state.phase == .failed(failure) }
        await panel.settle()
        #expect(panel.state.openNotice == nil && panel.world.requests.value.count == 1)
        panel.expectClosed()
        await panel.close()
    }

    @Test(arguments: [ScreenGuideFailure.timedOut, .rateLimited, .requestFailed])
    func aFailureThatMayPassKeepsTheSession(failure: ScreenGuideFailure) async {
        let panel = InstantPanel.open()
        panel.world.failure.setValue(failure)
        await panel.tap()
        await panel.say("What is this?")
        await panel.until("the failure") { panel.state.phase == .failed(failure) }
        await panel.settle()
        #expect(panel.isListening)
        await panel.close()
    }

    // MARK: Changes while nothing is said

    @Test(arguments: Change.allCases) func aChangeEndsASilentSession(change: Change) async {
        let panel = InstantPanel.open()
        await panel.tap()
        change.apply(to: panel.world)
        panel.world.changes.send(())
        await panel.settle()
        #expect(panel.state.openNotice == .modelChanged && panel.world.requests.value.isEmpty)
        panel.expectClosed()
        await panel.close()
    }

    @Test func anotherModelForOperatingAppsEndsASilentSession() async {
        let panel = InstantPanel.open()
        await panel.tap()
        panel.world.actModel.setValue(ModelFixture.luna)
        panel.world.changes.send(())
        await panel.settle()
        #expect(panel.state.openNotice == .modelChanged)
        panel.expectClosed()
        await panel.close()
    }

    /// The user did that, so there is nothing to tell.
    @Test func turningTheSettingOffEndsASilentSessionWithoutANotice() async {
        let panel = InstantPanel.open()
        await panel.tap()
        panel.world.opens.setValue(false)
        panel.world.changes.send(())
        await panel.settle()
        #expect(panel.state.openNotice == nil)
        panel.expectClosed()
        await panel.close()
    }

    /// The microphone is closed for the moment, but would open again.
    @Test func theSettingAlsoEndsAPausedSession() async {
        let panel = InstantPanel.open()
        await panel.tap()
        panel.world.speechActivity.send(true)
        await panel.settle()
        #expect(panel.state.open?.stage == .idle)
        panel.world.opens.setValue(false)
        panel.world.changes.send(())
        await panel.settle()
        panel.expectClosed()
        await panel.close()
    }

    /// The microphone would hear its voice.
    @Test func turningVoiceOverOnEndsTheSession() async {
        let panel = InstantPanel.open()
        await panel.tap()
        panel.world.isVoiceOverOn.setValue(true)
        panel.world.changes.send(())
        await panel.settle()
        panel.expectClosed()
        await panel.close()
    }

    @Test func aChangeInTheMiddleOfASentenceLetsTheRunGoOn() async {
        let panel = InstantPanel.open(change: InstantPanel.run)
        await panel.tap()
        await panel.begin("Make it")
        #expect(panel.state.act?.isHolding == true)
        panel.world.opens.setValue(false)
        panel.world.changes.send(())
        await panel.settle()
        #expect(panel.state.act?.isHolding == false && panel.state.act?.messages == ["Make a note"])
        panel.expectClosed()
        await panel.close()
    }

    /// Settings change all the time.
    @Test func aChangeOfSomethingElseIsNotNoticed() async {
        let panel = InstantPanel.open()
        await panel.tap()
        await panel.begin("What")
        for _ in 0..<3 { panel.world.changes.send(()) }
        await panel.settle()
        #expect(panel.isListening && panel.state.open?.transcript == "What" && panel.world.count("listen") == 2)
        #expect(panel.state.openNotice == nil)
        await panel.close()
    }

    @Test func theNextTapUsesTheNewModel() async {
        let panel = InstantPanel.open()
        await panel.tap()
        panel.world.select(ModelFixture.llava)
        panel.world.changes.send(())
        await panel.settle()
        panel.expectClosed()
        await panel.tap()
        #expect(panel.isListening && panel.state.openNotice == nil)
        await panel.say("What is this?")
        await panel.until("the answer") { panel.state.turns.count == 1 }
        #expect(panel.world.requests.value.map(\.model) == [ModelFixture.llava])
        #expect(panel.world.requests.value.map(\.destinationID) == ["ollama"])
        await panel.close()
    }
}
