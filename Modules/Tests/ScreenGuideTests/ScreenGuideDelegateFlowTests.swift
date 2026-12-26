import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Where drafts come from, and that nothing but the button turns one into a task.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideDelegateFlowTests {
    private nonisolated static let reply = #"{"answer":"Check the draft.","act":true,"app":{"action":"open","name":"Orca"},"teach":true,"delegate":{"title":"Fix keys","task":"They do not stay."}}"#
    private nonisolated static let step = #"{"step":{"type":"delegate","title":"Fix keys","task":"They do not stay.","reason":"r"}}"#

    private let orders = LockIsolated<[ScreenGuideDelegateOrder]>([])
    private let creating = InstantGate()

    /// `isOpen` for a panel with the open microphone.
    private func panel(isOn: Bool = true, isInstalled: Bool = true, isOpen: Bool = false, reply: String = reply) -> InstantPanel {
        let panel = isOpen ? InstantPanel.open() : InstantPanel()
        panel.world.reply.setValue(reply)
        panel.store.dependencies.screenGuideDelegate = ScreenGuideDelegateClient(
            isOn: { isOn }, isAvailable: { isInstalled },
            targets: { .success(.init(projects: [.init(id: "p", name: "Notes")], agents: [.init(id: "a", name: "A", isDefault: true)])) },
            create: { [orders, creating] order in
                orders.withValue { $0.append(order) }
                await creating.wait()
                return nil
            }
        )
        return panel
    }

    private func drafted(_ panel: InstantPanel, _ question: String = "Give this to Orca for Notes") async {
        await panel.submit(question)
        await panel.until("the draft") { panel.state.delegate?.stage == .editing }
        await panel.world.clock.advance(by: ScreenGuideFeature.armDelay)
        await panel.until("a draft that can be created") { panel.state.delegate?.canCreate == true }
    }

    @Test func aQuestionLeadsToADraftAndNothingElse() async {
        let panel = panel()
        await drafted(panel)
        #expect(panel.state.act == nil && panel.state.app == nil && panel.state.teach == nil && panel.world.deeds.isEmpty)
        #expect(panel.state.delegate?.text.contains("- Give this to Orca for Notes") == true)
        #expect(panel.world.requests.value.first?.systemInstructions.contains("coding agent in Orca") == true)
        // The names of projects and agents stay here.
        #expect(panel.world.requests.value.allSatisfy { !$0.prompt.contains("\"p\"") })
        #expect(orders.value.isEmpty)
        await panel.store.send(.delegate(.createTapped))
        await panel.until("the order") { orders.value.count == 1 }
        #expect(panel.state.isBusy)
        creating.open()
        await panel.until("the end") { panel.state.delegate?.stage == .created }
        #expect(orders.value.first?.text.contains("They do not stay.") == true)
        await panel.close()
    }

    @Test(arguments: [(false, true), (true, false)])
    func withoutTheSettingOrOrcaThereIsOnlyTheAnswer(isOn: Bool, isInstalled: Bool) async {
        let panel = panel(isOn: isOn, isInstalled: isInstalled, reply: #"{"answer":"A","delegate":{"title":"T","task":"X"}}"#)
        await panel.submit("Give this to Orca")
        await panel.until("the answer") { panel.state.phase == .answered("A") }
        #expect(panel.state.delegate == nil)
        #expect(panel.world.requests.value.first?.systemInstructions.contains("Orca") == false)
        await panel.close()
    }

    @Test func aHeldYesCreatesNothing() async {
        let panel = panel()
        panel.world.readiness.setValue(.ready(ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)))
        await drafted(panel)
        panel.world.reply.setValue(#"{"answer":"A"}"#)
        await panel.hold("yes")
        await panel.settle()
        #expect(orders.value.isEmpty)
        await panel.close()
    }

    @Test func anOpenYesNeedsTheHand() async {
        let panel = panel(isOpen: true)
        await drafted(panel)
        await panel.tap()
        await panel.until("listening") { panel.isListening }
        await panel.say("yes")
        #expect(orders.value.isEmpty && panel.state.delegate != nil && panel.state.open?.needsHand == true)
        // A draft the user works on is not replaced by what somebody says.
        await panel.store.send(.delegate(.textChanged("Mine")))
        await panel.settle()
        #expect(panel.state.open != nil && panel.world.recordings.value == 0)
        await panel.close()
    }

    @Test func aNewQuestionTheLockScreenAndCancelDropADraft() async {
        let panel = panel()
        await drafted(panel)
        await panel.store.send(.delegate(.declineTapped))
        #expect(panel.state.delegate == nil)
        await panel.store.send(.askAgainTapped)
        await drafted(panel)
        await panel.store.send(.askAgainTapped)
        #expect(panel.state.delegate == nil)
        await drafted(panel)
        await panel.store.send(.voice(.interrupted))
        #expect(panel.state.delegate == nil && orders.value.isEmpty)
        await panel.close()
    }

    /// Only looking in Orca, or a new conversation, ends the warning.
    @Test func thatATaskMayExistIsNotForgotten() async {
        let panel = panel()
        panel.store.dependencies.screenGuideDelegate.create = { _ in .unknown }
        await drafted(panel)
        await panel.store.send(.delegate(.createTapped))
        await panel.until("the unclear end") { panel.state.delegate?.stage == .uncertain }
        await panel.store.send(.voice(.interrupted))
        #expect(panel.state.delegate?.stage == .uncertain && panel.state.delegate?.text.isEmpty == true)
        await panel.store.send(.askAgainTapped)
        panel.world.reply.setValue(#"{"answer":"A"}"#)
        await panel.submit("Something else")
        await panel.until("the answer") { panel.state.phase == .answered("A") }
        #expect(panel.state.delegate?.stage == .uncertain)
        await panel.store.send(.delegate(.openOrcaTapped))
        await panel.store.send(.askAgainTapped)
        #expect(panel.state.delegate == nil)
        await panel.close()
    }

    @Test func aRecordingWithoutWordsKeepsWhatTheUserWrote() async {
        let panel = panel()
        panel.world.readiness.setValue(.ready(ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)))
        await drafted(panel)
        await panel.store.send(.delegate(.textChanged("Mine")))
        await panel.hold("")
        await panel.until("the answer again") { panel.state.phase == .answered("Check the draft.") }
        #expect(panel.state.delegate?.text == "Mine" && orders.value.isEmpty)
        await panel.close()
    }

    /// Locked before the reply was there.
    @Test func aLockedMacGetsNoDraft() async {
        let panel = panel()
        let gate = panel.world.hold(.capture)
        await panel.submit("Give this to Orca")
        await panel.until("the capture") { panel.world.has("capture") }
        await panel.store.send(.voice(.interrupted))
        gate.open()
        await panel.until("the answer") { panel.state.phase == .answered("Check the draft.") }
        #expect(panel.state.delegate == nil)
        await panel.close()
    }

    @Test func whatIsBeingCreatedGoesOnWithoutThePanel() async {
        let panel = panel()
        let wasCancelled = LockIsolated(false), ended = LockIsolated(false)
        panel.store.dependencies.screenGuideDelegate.create = { [creating, orders] order in
            orders.withValue { $0.append(order) }
            await creating.wait()
            wasCancelled.setValue(Task.isCancelled)
            ended.setValue(true)
            return nil
        }
        await drafted(panel)
        await panel.store.send(.delegate(.createTapped))
        await panel.until("the order") { orders.value.count == 1 }
        await panel.store.send(.voice(.interrupted))
        #expect(panel.state.delegate?.stage == .creating)
        await panel.store.send(.dismissTapped)
        #expect(panel.state.delegate == nil && !ended.value)
        creating.open()
        await panel.until("the end of the command") { ended.value }
        #expect(!wasCancelled.value)
        await panel.close()
    }

    /// Also where ordinary steps run without asking.
    @Test func aRunEndsWithADraft() async {
        let panel = panel(reply: #"{"answer":"I will look.","act":true}"#)
        panel.world.skipsConfirming.setValue(true)
        let requests = LockIsolated<[ScreenGuideModelRequest]>([])
        panel.store.dependencies.screenGuideModel.stream = answering { request in
            requests.withValue { $0.append(request) }
            return request.effort == nil ? #"{"answer":"I will look.","act":true}"# : Self.step
        }
        await panel.submit("Find the latest mail and give it to Orca for Notes")
        await panel.until("the offer") { panel.state.act?.stage == .offered }
        await panel.settle()
        await panel.world.clock.advance(by: ScreenGuideFeature.armDelay)
        await panel.until("the draft") { panel.state.delegate?.stage == .editing }
        #expect(panel.state.act?.isRunning == false && panel.state.interjection == nil)
        #expect(panel.state.delegate?.text.contains("- Find the latest mail and give it to Orca for Notes") == true)
        #expect(requests.value.last?.systemInstructions.contains("coding agent in Orca") == true)
        await panel.world.clock.advance(by: .seconds(5))
        await panel.settle()
        #expect(orders.value.isEmpty)
        await panel.store.send(.askAgainTapped)
        #expect(panel.state.lastRun?.wasDone == true)
        await panel.close()
    }

    @Test func aRunMayNotDraftWithTheSettingOff() async {
        let panel = panel(isOn: false)
        panel.world.skipsConfirming.setValue(true)
        panel.store.dependencies.screenGuideModel.stream = answering { request in
            request.effort == nil ? #"{"answer":"I will look.","act":true}"# : Self.step
        }
        await panel.submit("Give it to Orca")
        await panel.until("the offer") { panel.state.act?.stage == .offered }
        await panel.settle()
        await panel.world.clock.advance(by: ScreenGuideFeature.armDelay)
        await panel.until("the end") { panel.state.act?.stage == .finished(.badStep) }
        #expect(panel.state.delegate == nil)
        await panel.close()
    }

    @Test func theSettingIsExplainedFirst() async {
        let isOn = LockIsolated(false)
        let store = TestStore(initialState: ScreenGuideSettingsFeature.State()) { ScreenGuideSettingsFeature() } withDependencies: {
            $0.screenGuideDelegate = ScreenGuideDelegateClient(isOn: { isOn.value }, setIsOn: { isOn.setValue($0) })
        }
        await store.send(.delegateToggled(true)) { $0.isExplainingDelegate = true }
        #expect(!isOn.value)
        await store.send(.delegateConfirmed) { $0.isExplainingDelegate = false; $0.allowsDelegate = true }
        #expect(isOn.value)
        await store.send(.delegateToggled(false)) { $0.allowsDelegate = false }
        #expect(!isOn.value)
    }
}
