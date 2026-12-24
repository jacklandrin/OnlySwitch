import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Runs that begin by opening the app the reply to the question named, before anything is read or sent.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActStartAppTests {
    private typealias World = ActWorld
    private typealias Sky = SkyFixture
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature
    private nonisolated static let calculator = "open com.apple.calculator"

    /// Started, without waiting for a request.
    private func started(
        _ world: ActWorld = .mac(), with name: String = "Calculator", isUnattended: Bool = true,
        change: (inout Feature.State) -> Void = { _ in }
    ) async -> ActRun {
        let run = ActRun.on(world, isUnattended: isUnattended) { $0.startApp = name; change(&$0) }
        await run.store.send(.startTapped)
        return run
    }

    private func previewed(_ run: ActRun) async {
        await run.until("the preview") { run.isPreviewing && run.shown == ID(1) }
    }

    // MARK: Opening

    @Test(arguments: ["Calculator", "计算器"])
    func theAppIsOpenedBeforeAnythingIsReadOrSent(name: String) async {
        let run = await started(with: name)
        await previewed(run)
        await run.advance(Feature.previewTime - .milliseconds(1))
        #expect(run.isPreviewing && run.world.calls.value.isEmpty)
        await run.advance(.milliseconds(1))
        await run.looked(1)
        #expect(run.world.calls.value == [Self.calculator, "observe 2", "ask"])
        #expect(run.store.state.context == Sky.calculator && run.store.state.hasApp && run.store.state.generation == 2)
        #expect(run.store.state.records.map(\.id) == [ID(1)] && run.outcomes == [.appOpened])
        #expect(run.sent(1).contains("Rechner") && run.sent(1).contains("the app was opened"))
        run.reply(1, World.press(1))
        await run.pass(2, 0)
        await run.looked(2)
        run.reply(2, World.done)
        await run.ended(.done("Ready"))
        #expect(run.world.deeds == [Self.calculator, "perform 2.0 One"])
    }

    @Test(arguments: ["setting", "VoiceOver"])
    func otherwiseOpeningIsConfirmed(reason: String) async {
        let world = World.mac()
        world.isVoiceOverOn.setValue(reason == "VoiceOver")
        let run = await started(world, isUnattended: reason != "setting")
        await run.until("the step") { run.warnings != nil }
        #expect(run.warnings == [] && run.shown == ID(1))
        // Too early.
        await run.store.send(.confirmTapped(ID(1)))
        await run.advance(.seconds(5))
        #expect(run.world.calls.value.isEmpty)
        await run.armed(1, 0)
        await run.store.send(.confirmTapped(ID(1)))
        await run.looked(1)
        #expect(run.world.calls.value == [Self.calculator, "observe 2", "ask"] && run.store.state.context == Sky.calculator)
        await run.close()
    }

    @Test(arguments: [
        ("Terminal", ScreenGuideStepOutcome.deniedApp, "not allowed for this app"), ("1Password", .deniedApp, "not allowed for this app"),
        ("Nothing", .noSuchApp, "no single app has this name"), ("Photoshop", .noSuchApp, "no single app has this name"),
    ])
    func anAppThatIsNotOpenedIsReportedToTheModel(name: String, outcome: ScreenGuideStepOutcome, text: String) async {
        let run = await started(with: name)
        await previewed(run)
        await run.advance(Feature.previewTime)
        await run.looked(1)
        #expect(run.outcomes == [outcome] && run.world.calls.value == ["observe 2", "ask"])
        #expect(run.store.state.context == Sky.notes && run.store.state.appFailures == 1 && run.sent(1).contains(text))
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 2)
        await run.looked(2)
        #expect(run.outcomes == [outcome, .appOpened])
        await run.close()
    }

    @Test func anAppThatNeverAnswersEndsTheRun() async {
        let world = World.mac()
        world.appGate.setValue(AsyncStream.makeStream(of: Void.self).stream)
        let run = await started(world)
        await run.passApp(Self.calculator, 1)
        await run.advance(Feature.appLimit - .milliseconds(1))
        #expect(run.isPerforming)
        await run.advance(.milliseconds(1))
        await run.ended(.timeLimit)
        #expect(run.outcomes == [.unconfirmed] && run.model.requests.value.isEmpty)
    }

    // MARK: Looking first after all

    @Test func withoutAppControlItLooks() async {
        let world = World.mac()
        world.allowsApps.setValue(false)
        let run = await started(world)
        await run.asked(1)
        #expect(run.world.calls.value == ["observe 1", "ask"] && run.store.state.generation == 1)
        await run.close()
    }

    @Test(arguments: ["Notes", "NOTES"])
    func anAppThatIsAlreadyInFrontIsNotOpened(name: String) async {
        let run = await started(with: name)
        await run.asked(1)
        #expect(run.world.calls.value == ["observe 1", "ask"] && run.store.state.records.isEmpty)
        await run.close()
    }

    /// Opening it is what makes it show a window.
    @Test func anAppInFrontWithoutAWindowIsOpened() async {
        let run = await started(.mac(front: Sky.windowless(Sky.notes)), with: "Notes") { $0.hasApp = false }
        await run.passApp("open com.apple.Notes", 1)
        await run.looked(1)
        #expect(run.store.state.context == Sky.notes && run.store.state.hasApp && run.outcomes == [.appOpened])
        await run.close()
    }

    // MARK: Stopping and turning off

    @Test(arguments: [
        (ScreenGuideActFeature.Action.stopTapped, ScreenGuideActEnd.stopped), (.heard("Stop"), .stopped), (.frontChanged(79), .blocked(.leftApp)),
    ])
    func whatEndsTheRunDuringThePreviewOpensNothing(action: ScreenGuideActFeature.Action, end: ScreenGuideActEnd) async {
        let run = await started()
        await previewed(run)
        await run.advance(.seconds(1))
        await run.store.send(action)
        await run.ended(end)
        await run.store.send(.previewEnded(ID(1)))
        await run.expectNothingMore(end)
        #expect(run.world.deeds.isEmpty && run.world.looks == 0 && run.model.requests.value.isEmpty)
    }

    /// Before the run began, nobody watched which app is in front.
    @Test(arguments: [ScreenGuideActBlock.leftApp, .secureInput, .noAccess])
    func whoeverIsBusyElsewhereIsNotInterrupted(block: ScreenGuideActBlock) async {
        let run = await started()
        if block == .leftApp { run.world.front.setValue(Sky.textEdit) } else { run.world.block.setValue(block) }
        await previewed(run)
        await run.advance(Feature.previewTime)
        await run.ended(.blocked(block))
        #expect(run.world.deeds.isEmpty && run.world.looks == 0 && run.model.requests.value.isEmpty)
    }

    @Test func aRunCanBeginInAnAppThatMayNotBeOperated() async {
        let run = await started(.mac(front: Sky.terminal)) { $0.hasApp = false }
        await run.passApp(Self.calculator, 1)
        await run.looked(1)
        #expect(run.outcomes == [.appOpened] && run.store.state.context == Sky.calculator)
        await run.close()
    }

    /// Nothing was read before the app opened, so its missing window is no sign of standing still.
    @Test func theFirstLookIsComparedWithNothing() async {
        let world = World.mac()
        world.onApp.setValue { [front = world.front] _ in
            front.setValue(Sky.windowless(Sky.calculator))
            return .opened
        }
        let run = await started(world)
        await run.passApp(Self.calculator, 1)
        await run.looked(1)
        #expect(run.store.state.last?.unchanged == 0)
        run.reply(1, "nonsense")
        await run.looked(2)
        #expect(run.isRunning && run.store.state.last?.unchanged == 1)
        await run.close()
    }

    @Test(arguments: ["act", "apps"])
    func turnedOffDuringThePreviewNothingIsOpened(setting: String) async {
        let run = await started()
        await previewed(run)
        if setting == "act" { run.world.allowsAct.setValue(false) } else { run.world.allowsApps.setValue(false) }
        await run.advance(Feature.previewTime)
        await run.ended(.notAllowed)
        #expect(run.world.deeds.isEmpty && run.model.requests.value.isEmpty)
    }

    // MARK: Speaking meanwhile

    @Test func aMessageDuringThePreviewDropsTheOpening() async {
        let run = await started()
        await previewed(run)
        await run.advance(.seconds(1))
        await run.store.send(.heard("Do it here instead"))
        await run.asked(1)
        await run.store.send(.previewEnded(ID(1)))
        await run.advance(.seconds(10))
        #expect(run.world.calls.value == ["observe 2", "ask"] && run.store.state.records.isEmpty && run.stage == .looking)
        #expect(run.store.state.context == Sky.notes && run.sent(1).contains("\n1. Do the sum\n2. Do it here instead\n"))
        await run.close()
    }

    @Test func aMessageWhileTheAppOpensIsSentWithTheFirstRequest() async {
        let world = World.mac()
        let gate = AsyncStream.makeStream(of: Void.self)
        world.appGate.setValue(gate.stream)
        let run = await started(world)
        await run.passApp(Self.calculator, 1)
        await run.store.send(.heard("Then add 8"))
        #expect(run.isPerforming && run.world.looks == 0)
        gate.continuation.yield()
        await run.looked(1)
        #expect(run.store.state.context == Sky.calculator && run.outcomes == [.appOpened])
        #expect(run.sent(1).contains("\n1. Do the sum\n2. Then add 8\n"))
        await run.close()
    }

    @Test func thePreviewBeginsAgainAfterSpeaking() async {
        let run = await started()
        await previewed(run)
        await run.advance(.seconds(1))
        await run.store.send(.holding(true))
        await run.store.send(.previewEnded(ID(1)))
        await run.advance(.seconds(20))
        #expect(run.world.calls.value.isEmpty && run.isRunning)
        await run.store.send(.holding(false))
        await previewed(run)
        await run.advance(Feature.previewTime - .milliseconds(1))
        #expect(run.world.calls.value.isEmpty)
        await run.advance(.milliseconds(1))
        await run.looked(1)
        #expect(run.outcomes == [.appOpened])
        await run.close()
    }
}

/// From the question to the opened app.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideStartAppQuestionTests {
    private typealias Feature = ScreenGuideFeature
    private nonisolated static let question = "open Safari and find a train"

    private func answered(_ fields: String, change: (InstantWorld) -> Void = { _ in }) async -> InstantPanel {
        let world = InstantWorld()
        world.skipsConfirming.setValue(true)
        world.speaks.setValue(false)
        world.apps.setValue(SkyFixture.installed)
        world.reply.setValue(#"{"answer":"I can do that.",\#(fields)}"#)
        change(world)
        let panel = InstantPanel(world)
        await panel.submit(Self.question)
        await panel.until("the answer") { panel.state.phase == .answered("I can do that.") }
        await panel.settle()
        return panel
    }

    private func advance(_ panel: InstantPanel, _ duration: Duration) async {
        await panel.world.clock.advance(by: duration)
        await panel.settle()
    }

    @Test func theQuestionIsTheOnlyRequestBeforeTheAppOpens() async {
        let panel = await answered(#""act":true,"start_app":"Safari""#)
        #expect(panel.state.act?.stage == .offered && panel.state.act?.startApp == "Safari")
        await advance(panel, Feature.armDelay)
        await panel.until("the preview") { if case .previewing? = panel.state.act?.stage { true } else { false } }
        #expect(panel.world.deeds.isEmpty && panel.state.interjection != nil)
        await advance(panel, ScreenGuideActFeature.previewTime)
        await panel.until("the app") { panel.world.deeds == ["open com.apple.Safari"] }
        #expect(panel.world.requests.value.count == 1 && !panel.world.has("observe"))
        // It waits until the app is in front.
        await panel.settle()
        panel.world.front.setValue(InstantWorld.safari)
        // And until its window stands still.
        for _ in 0...ScreenGuideActFeature.quietChecks { await advance(panel, ScreenGuideActFeature.frontInterval) }
        await panel.until("the run's first request") { panel.world.requests.value.count == 2 }
        #expect(panel.world.count("observe") == 1 && panel.state.act?.context == InstantWorld.safari)
        #expect(panel.world.requests.value.last?.prompt.contains("the app was opened") == true)
        #expect(panel.state.act?.goal == Self.question)
        await panel.close()
    }

    @Test func withoutAppControlTheNameIsNotUsed() async {
        let panel = await answered(#""act":true,"start_app":"Safari""#) { $0.allowsApps.setValue(false) }
        #expect(panel.state.act?.stage == .offered && panel.state.act?.startApp == nil)
        await panel.close()
    }

    @Test func withoutARunNothingIsOpened() async {
        let panel = await answered(#""start_app":"Safari""#)
        await advance(panel, .seconds(5))
        #expect(panel.state.act == nil && panel.state.app == nil && panel.world.deeds.isEmpty)
        await panel.close()
    }

    @Test func aMalformedNameStillOffersTheRun() async {
        let panel = await answered(#""act":true,"start_app":["Safari"]"#)
        #expect(panel.state.act?.stage == .offered && panel.state.act?.startApp == nil)
        await panel.close()
    }
}

struct ScreenGuideStartAppReplyTests {
    private func parse(_ json: String) throws -> ScreenGuideReply {
        try ScreenGuideReplyParser.parse(#"{"answer":"A","act":true,"start_app":\#(json)}"#)
    }

    @Test func theNameIsParsed() throws {
        #expect(try parse(#"" 备忘录 \n""#).startApp == "备忘录")
        let longest = String(repeating: "a", count: ScreenGuideAppRequest.nameLimit)
        #expect(try parse(#""\#(longest)""#).startApp == longest)
        #expect(try ScreenGuideReplyParser.parse(#"{"answer":"A","act":true}"#).startApp == nil)
    }

    /// The flags are 60 characters, but 120 scalars.
    @Test(arguments: [
        "\"\"", #"" \n""#, "5", "true", "null", #"["Safari"]"#, #"{"name":"Safari"}"#,
        #""\#(String(repeating: "a", count: 101))""#, #""\#(String(repeating: "🇩🇪", count: 60))""#,
    ])
    func aMalformedNameCostsNothingElse(json: String) throws {
        #expect(try parse(json) == ScreenGuideReply(answer: "A", target: nil, offersAct: true))
    }

    @Test func thePromptMentionsItOnlyWhereARunMayOpenApps() {
        #expect(ScreenGuidePrompt.systemInstructions(canAct: true, canUseApps: true).contains(#""start_app""#))
        #expect(!ScreenGuidePrompt.systemInstructions(canAct: true).contains("start_app"))
        #expect(!ScreenGuidePrompt.systemInstructions(canUseApps: true).contains("start_app"))
    }
}
