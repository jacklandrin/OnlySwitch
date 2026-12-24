import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Runs that begin without a click, and which questions lead to a run at all.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActAutoStartTests {
    private typealias Feature = ScreenGuideFeature

    private func makePanel(isUnattended: Bool = true, context: ScreenGuideContext = ActFixture.context) -> InstantPanel {
        let world = InstantWorld()
        world.skipsConfirming.setValue(isUnattended)
        world.speaks.setValue(false)
        world.reply.setValue(#"{"answer":"I can do that.","act":true}"#)
        return InstantPanel(world, context: context)
    }

    private func offered(_ panel: InstantPanel) async {
        await panel.submit("Make a note")
        await panel.until("the offer") { panel.state.act != nil }
        await panel.settle()
        #expect(panel.state.act?.stage == .offered)
    }

    private func advance(_ panel: InstantPanel, _ duration: Duration) async {
        await panel.world.clock.advance(by: duration)
        await panel.settle()
    }

    /// In a browser too: its steps ask anyway.
    @Test(arguments: [ActFixture.context, InstantWorld.safari])
    func withoutAskingARunStartsByItself(context: ScreenGuideContext) async {
        let panel = makePanel(context: context)
        await offered(panel)
        #expect(panel.state.act?.isUnattended == true && panel.state.interjection == nil)
        await advance(panel, Feature.armDelay - .milliseconds(1))
        #expect(panel.state.act?.stage == .offered && !panel.world.has("observe"))
        await advance(panel, .milliseconds(1))
        await panel.until("the first look") { panel.world.has("observe") }
        #expect(panel.state.act?.isRunning == true && panel.state.interjection == ScreenGuideInterjection())
        await panel.close()
    }

    @Test func otherwiseItWaitsForStart() async {
        let panel = makePanel(isUnattended: false)
        await offered(panel)
        await advance(panel, .seconds(60))
        #expect(panel.state.act?.stage == .offered && !panel.world.has("observe"))
        await panel.store.send(.act(.startTapped))
        await panel.until("the first look") { panel.world.has("observe") }
        #expect(panel.state.interjection != nil)
        await panel.close()
    }

    @Test func turnedOffMeanwhileItDoesNotLook() async {
        let panel = makePanel()
        await offered(panel)
        panel.world.allowsAct.setValue(false)
        await advance(panel, Feature.armDelay)
        #expect(panel.state.act?.stage == .finished(.notAllowed) && !panel.world.has("observe"))
        await panel.close()
    }

    enum Refusal: CaseIterable { case dismiss, decline, askAgain }

    @Test(arguments: Refusal.allCases)
    func aRunThatWasTurnedDownDoesNotStart(refusal: Refusal) async {
        let panel = makePanel()
        await offered(panel)
        switch refusal {
        case .dismiss: await panel.store.send(.dismissTapped)
        case .decline: await panel.store.send(.act(.declineTapped))
        case .askAgain: await panel.store.send(.askAgainTapped)
        }
        await advance(panel, .seconds(5))
        #expect(panel.state.act == nil && !panel.world.has("observe"))
        await panel.close()
    }

    /// The user begins to say something else. After a slip the offer is back, and starts after its full time.
    @Test func itDoesNotStartWhileTheUserSpeaks() async {
        let panel = makePanel()
        await offered(panel)
        await advance(panel, .milliseconds(600))
        await panel.store.send(.voice(.pressed(ActFixture.context)))
        await advance(panel, .milliseconds(200))
        #expect(panel.state.phase.isListening && panel.state.act?.stage == .offered && !panel.world.has("observe"))
        await panel.store.send(.voice(.released))
        await advance(panel, Feature.armDelay)
        await panel.until("the first look") { panel.world.has("observe") }
        await panel.close()
    }

    /// Nothing may move for whoever comes back.
    @Test(arguments: [true, false])
    func itDoesNotStartOnceTheMacWasLocked(isAnswered: Bool) async {
        let panel = makePanel()
        if isAnswered {
            await offered(panel)
            await panel.store.send(.voice(.interrupted))
        } else {
            let gate = panel.world.hold(.capture)
            await panel.submit("Make a note")
            await panel.until("the capture") { panel.world.has("capture") }
            await panel.store.send(.voice(.interrupted))
            gate.open()
            await panel.until("the answer") { panel.state.phase == .answered("I can do that.") }
        }
        await advance(panel, .seconds(5))
        #expect(panel.state.act?.isRunning != true && !panel.world.has("observe"))
        await panel.close()
    }

    // MARK: Which question becomes a run

    private nonisolated static let windowless = SkyFixture.windowless(ActFixture.context)

    /// The app in front, whether it can be operated, whether apps may be opened, and whether a run is offered.
    @Test(arguments: [
        (ActFixture.context, false, true, true), (ActFixture.context, false, false, false), (ActFixture.context, true, false, true),
        (windowless, false, true, true), (windowless, true, false, false),
    ])
    func aRunNeedsAnAppItCanOperateOrOpen(context: ScreenGuideContext, isAvailable: Bool, allowsApps: Bool, isOffered: Bool) async {
        let panel = makePanel(isUnattended: false, context: context)
        panel.world.isAvailable.setValue(isAvailable)
        panel.world.allowsApps.setValue(allowsApps)
        await panel.submit("Make a note")
        await panel.until("the answer") { panel.state.phase == .answered("I can do that.") }
        #expect((panel.state.act != nil) == isOffered)
        #expect(panel.world.requests.value.first?.systemInstructions.contains(#""act": true"#) == isOffered)
        await panel.close()
    }

    @Test func aRunWinsOverOpeningAnApp() async {
        let panel = makePanel(isUnattended: false)
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true,"app":{"action":"open","name":"Safari"}}"#)
        await panel.submit("open Safari and find a train")
        await panel.until("the answer") { panel.state.phase == .answered("I can do that.") }
        await panel.settle()
        #expect(panel.state.act?.goal == "open Safari and find a train" && panel.state.app == nil && panel.world.deeds.isEmpty)
        await panel.close()
    }

    /// Without runs, opening the app is better than nothing.
    @Test func withoutRunsTheAppIsOpened() async {
        let panel = makePanel(isUnattended: false)
        panel.world.allowsAct.setValue(false)
        panel.world.reply.setValue(#"{"answer":"I can do that.","act":true,"app":{"action":"open","name":"Safari"}}"#)
        await panel.submit("open Safari and find a train")
        await panel.finished()
        #expect(panel.state.act == nil && panel.world.deeds == ["open safari"])
        await panel.close()
    }
}
