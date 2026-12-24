import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Apps that cannot be opened or operated, and what comes to the front during a run.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActAppEndTests {
    private typealias World = ActWorld
    private typealias Sky = SkyFixture
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature
    private nonisolated static let calculator = "open com.apple.calculator"

    private nonisolated static let windowless = SkyFixture.windowless(SkyFixture.textEdit)

    // MARK: Looking without an app

    /// A denied app, an app without a window, and OnlySwitch itself.
    @Test(arguments: [SkyFixture.terminal, windowless, SkyFixture.own])
    func nothingAboutAnAppThatCannotBeOperatedIsSent(front: ScreenGuideContext) async {
        let run = ActRun.on(.mac(front: front))
        await run.start()
        #expect(!run.store.state.hasApp && run.end == nil)
        #expect(run.world.calls.value == ["observe 1", "ask"] && run.model.requests.value.first?.jpeg == nil)
        if !front.appName.isEmpty { #expect(!run.sent(1).contains(front.appName)) }
        #expect(run.sent(1).contains(#""type": "open_app""#) && !run.sent(1).contains(#""type": "press""#))
        // The window of this look has no frame, which must not make the step out of date.
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        await run.looked(2)
        #expect(run.store.state.context == Sky.calculator && run.store.state.hasApp && run.sent(2).contains(#""type": "press""#))
        await run.close()
    }

    @Test func withoutAnAppThereIsAlsoAnEnd() async {
        let run = ActRun.on(.mac(front: Sky.terminal))
        await run.start()
        run.reply(1, World.done)
        await run.ended(.done("Ready"))
    }

    @Test(arguments: [ActWorld.press(1), ActWorld.scroll, ActWorld.need, ActFixture.step(#""type":"click","x":5,"y":5,"count":1,"label":"A""#)])
    func withoutAnAppNothingElseIsValid(line: String) async {
        let run = ActRun.on(.mac(front: Sky.terminal))
        await run.start()
        run.reply(1, line)
        await run.asked(2)
        #expect(run.store.state.badReplies == 1 && run.world.deeds.isEmpty && !run.world.calls.value.contains("picture"))
        await run.close()
    }

    @Test(arguments: [ScreenGuideActBlock.noAccess, .secureInput, .leftApp])
    func otherBlocksEndTheRun(block: ScreenGuideActBlock) async {
        let world = World.mac()
        world.onObserve.setValue { _, _ in throw ScreenGuideActEnd.blocked(block) }
        let run = ActRun.on(world)
        await run.store.send(.startTapped)
        await run.ended(.blocked(block))
        #expect(run.model.requests.value.isEmpty)
    }

    @Test(arguments: [(SkyFixture.terminal, ScreenGuideActEnd.blocked(.deniedApp)), (windowless, .windowUnavailable)])
    func withoutAppControlSuchAnAppEndsTheRun(front: ScreenGuideContext, end: ScreenGuideActEnd) async {
        let world = World.mac(front: front)
        world.allowsApps.setValue(false)
        let run = ActRun.on(world)
        await run.store.send(.startTapped)
        await run.ended(end)
        #expect(run.model.requests.value.isEmpty)
    }

    /// The user turned it off after a look without an app.
    @Test func turnedOffLaterTheNextLookEndsTheRun() async {
        let run = ActRun.on(.mac(front: Sky.terminal))
        await run.start()
        run.world.allowsApps.setValue(false)
        run.reply(1, "Sure!")
        await run.ended(.blocked(.deniedApp))
        #expect(run.model.requests.value.count == 1)
    }

    // MARK: Apps that are not opened

    @Test(arguments: [("Terminal", ScreenGuideStepOutcome.deniedApp), ("系统设置", .deniedApp), ("1Password", .deniedApp), ("Nothing", .noSuchApp), ("Photoshop", .noSuchApp)])
    func anAppThatIsNotOpenedIsReportedAndTheModelMayTryAnother(name: String, outcome: ScreenGuideStepOutcome) async {
        let run = ActRun.on(.mac(isStill: true))
        await run.start()
        run.reply(1, Sky.open(name))
        await run.until("the preview") { run.isPreviewing || run.world.looks > 1 }
        await run.advance(Feature.previewTime)
        await run.looked(2)
        #expect(run.outcomes == [outcome] && run.world.deeds.isEmpty && run.store.state.context == Sky.notes)
        run.reply(2, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 2)
        await run.looked(3)
        #expect(run.outcomes == [outcome, .appOpened])
        await run.close()
    }

    /// Nothing changes in the window meanwhile, which must not end the run as no progress before the third.
    @Test(arguments: [SkyFixture.notes, SkyFixture.terminal])
    func theThirdAppThatIsNotOpenedEndsTheRun(front: ScreenGuideContext) async {
        let run = ActRun.on(.mac(front: front, isStill: true))
        await run.start()
        for (index, name) in ["Nothing", "Terminal", "Photoshop"].enumerated() {
            #expect(run.end == nil)
            await run.asked(index + 1)
            run.reply(index + 1, Sky.open(name))
            await run.until("app \(index)") { run.isPreviewing || run.outcomes.count > index }
            await run.advance(Feature.previewTime)
            await run.until("outcome \(index)") { run.outcomes.count > index }
        }
        await run.ended(.appUnavailable)
        #expect(run.outcomes == [.noSuchApp, .deniedApp, .noSuchApp] && run.model.requests.value.count == 3)
        #expect(run.world.deeds.isEmpty)
        await run.expectNothingMore(.appUnavailable)
    }

    /// They are counted in the whole run, not in a row.
    @Test func earlierFailuresCount() async {
        let run = ActRun.on(.mac()) { $0.appFailures = Feature.maximumAppFailures - 1 }
        await run.start()
        run.reply(1, Sky.open("Nothing"))
        await run.until("the preview") { run.isPreviewing || !run.isRunning }
        await run.advance(Feature.previewTime)
        await run.ended(.appUnavailable)
    }

    @Test func aFailedLaunchIsNoSuccess() async {
        let world = World.mac()
        world.onApp.setValue { _ in .openFailed }
        let run = ActRun.on(world)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        await run.looked(2)
        #expect(run.outcomes == [.failed] && run.store.state.context == Sky.notes && run.store.state.hasApp)
        await run.close()
    }

    @Test func whatWasNotDoneIsNotCounted() {
        let step = ScreenGuideStep(generation: 1, elementID: 0, operation: .openApp("A"), facts: ScreenGuideElementFacts(pid: 1, role: "", frame: .zero))
        let records = [ScreenGuideStepOutcome.noSuchApp, .deniedApp].map { ScreenGuideActRecord(step: step, outcome: $0) }
        #expect(ScreenGuideActReport.summary(.stopped, records: records) == ScreenGuideActReport.summary(.stopped, records: []))
        let opened = [ScreenGuideActRecord(step: step, outcome: .appOpened)]
        #expect(ScreenGuideActReport.summary(.stopped, records: opened) != ScreenGuideActReport.summary(.stopped, records: []))
    }

    // MARK: Turned off in the middle

    enum Moment: CaseIterable { case before, preview, confirming }

    @Test(arguments: Moment.allCases)
    func withoutAppControlNoAppIsOpened(moment: Moment) async {
        let run = ActRun.on(.mac(), isUnattended: moment != .confirming)
        await run.start()
        if moment == .before { run.world.allowsApps.setValue(false) }
        run.reply(1, Sky.open("Calculator"))
        switch moment {
        case .before: break
        case .preview:
            await run.until("the preview") { run.isPreviewing }
            run.world.allowsApps.setValue(false)
            await run.advance(Feature.previewTime)
        case .confirming:
            await run.armed(1, 0)
            run.world.allowsApps.setValue(false)
            await run.store.send(.confirmTapped(ID(1)))
        }
        await run.ended(.notAllowed)
        #expect(run.world.deeds.isEmpty)
        await run.expectNothingMore(.notAllowed)
    }

    @Test func turningActOffDuringThePreviewOpensNothing() async {
        let run = ActRun.on(.mac())
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.until("the preview") { run.isPreviewing }
        run.world.allowsAct.setValue(false)
        await run.advance(Feature.previewTime)
        await run.ended(.notAllowed)
        #expect(run.world.deeds.isEmpty)
    }

    // MARK: Time and stopping

    private func opening() async -> (run: ActRun, release: () -> Void) {
        let run = ActRun.on(.mac())
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.appGate.setValue(gate.stream)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        return (run, { gate.continuation.yield() })
    }

    /// macOS may ask before it opens an app, so the limit of other steps is too short.
    @Test func anAppHasItsOwnTimeLimit() async {
        let (run, _) = await opening()
        #expect(Feature.appLimit == .seconds(25))
        await run.advance(Feature.appLimit - .milliseconds(1))
        #expect(run.isPerforming)
        await run.advance(.milliseconds(1))
        await run.ended(.timeLimit)
        #expect(run.outcomes == [.unconfirmed])
        await run.expectNothingMore(.timeLimit)
    }

    @Test func stoppingWhileAnAppOpensDoesNothingInIt() async {
        let (run, release) = await opening()
        await run.store.send(.stopTapped)
        release()
        await run.advance(.seconds(6))
        await run.ended(.stopped)
        #expect(run.world.looks == 1 && run.world.deeds == [Self.calculator])
        await run.expectNothingMore(.stopped)
    }

    // MARK: What comes to the front

    /// The app itself, something in between, and another Space, before and after the launch has been answered.
    @Test(arguments: [77, 66, 42, nil] as [Int32?])
    func whatComesToTheFrontWhileAnAppOpensIsIgnored(pid: Int32?) async {
        let (run, release) = await opening()
        run.world.onApp.setValue { _ in .opened }
        await run.store.send(.frontChanged(pid))
        #expect(run.isPerforming && !run.store.state.isStopping)
        release()
        await run.advance(.milliseconds(300))
        await run.store.send(.frontChanged(pid))
        #expect(run.isPerforming && !run.store.state.isStopping)
        run.world.front.setValue(Sky.calculator)
        await run.looked(2)
        #expect(run.outcomes == [.appOpened] && run.store.state.context == Sky.calculator)
        await run.close()
    }

    @Test(arguments: [(77, nil), (42, .blocked(.leftApp)), (66, .blocked(.leftApp)), (nil, nil)] as [(Int32?, ScreenGuideActEnd?)])
    func afterwardsOnlyTheNewAppIsTheRunsOwn(pid: Int32?, end: ScreenGuideActEnd?) async {
        let run = ActRun.on(.mac())
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        await run.looked(2)
        // The system may tell this late.
        await run.store.send(.frontChanged(pid))
        await run.settle()
        #expect(run.end == end && run.isRunning == (end == nil) && run.store.state.context == Sky.calculator)
        await run.close()
    }

    @Test(arguments: [42, 77, nil] as [Int32?])
    func withoutAnAppStepTheUserLeavesTheRun(pid: Int32?) async {
        for isPreviewing in [false, true] {
            let run = ActRun.on(.mac())
            await run.start()
            if isPreviewing {
                run.model.write(lines: World.press(1))
                await run.until("the preview") { run.isPreviewing }
            }
            await run.store.send(.frontChanged(pid))
            await run.settle()
            #expect(run.end == (pid == 77 ? .blocked(.leftApp) : nil))
            await run.close()
        }
    }

    /// Another Space matters only when another app is in front there, or none.
    @Test(arguments: [SkyFixture.safari, nil]) func inAnotherSpaceWhatIsInFrontCounts(front: ScreenGuideContext?) async {
        let run = ActRun.on(.mac())
        await run.start()
        run.world.front.setValue(front)
        await run.store.send(.frontChanged(nil))
        await run.ended(.blocked(.leftApp))
    }

    /// The call that is under way ends by itself.
    @Test func leavingDuringAnOrdinaryStep() async {
        let run = ActRun.on(.mac())
        let gate = AsyncStream.makeStream(of: Void.self)
        run.world.gate.setValue(gate.stream)
        await run.start()
        run.model.write(lines: World.press(1))
        await run.pass(1, 0)
        await run.store.send(.frontChanged(77))
        #expect(run.store.state.isStopping)
        gate.continuation.yield()
        await run.ended(.blocked(.leftApp))
        #expect(run.outcomes == [.changed])
    }

    @Test func aChangeBeforeTheStartOrAfterTheEndMeansNothing() async {
        let run = ActRun.on(.mac())
        await run.store.send(.frontChanged(77))
        #expect(run.stage == .offered)
        await run.start()
        await run.store.send(.stopTapped)
        await run.store.send(.frontChanged(77))
        #expect(run.end == .stopped)
    }
}
