import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Opening and quitting apps as steps of one run.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActAppStepTests {
    private typealias World = ActWorld
    private typealias Sky = SkyFixture
    private typealias ID = ScreenGuideStep.ID
    private typealias Feature = ScreenGuideActFeature
    private nonisolated static let calculator = "open com.apple.calculator"

    @Test func aRunGoesOnInTheAppItOpened() async {
        let run = ActRun.on(.mac())
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        await run.looked(2)
        #expect(run.store.state.context == Sky.calculator && run.store.state.hasApp)
        #expect(run.world.contexts.value.map(\.pid) == [42, 77])
        #expect(run.outcomes == [.appOpened])
        #expect(run.store.state.records.first?.step.operation == .openApp("Calculator"))
        #expect(run.store.state.records.first?.step.elementID == 0)
        #expect(run.sent(2).contains("Rechner"))
        // Judged as a control of the new app, not of the one the question was asked in.
        run.reply(2, World.press(1))
        await run.pass(2, 0)
        await run.looked(3)
        run.reply(3, World.done)
        await run.ended(.done("Ready"))
        #expect(run.world.deeds == [Self.calculator, "perform 2.0 One"])
    }

    @Test func otherwiseOpeningIsConfirmed() async {
        let run = ActRun.on(.mac(), isUnattended: false)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.until("the step") { run.warnings != nil }
        #expect(run.warnings == [])
        await run.store.send(.confirmTapped(ID(1)))
        await run.advance(.seconds(5))
        #expect(run.world.deeds.isEmpty)
        await run.armed(1, 0)
        await run.store.send(.confirmTapped(ID(1)))
        await run.looked(2)
        #expect(run.world.deeds == [Self.calculator] && run.store.state.context == Sky.calculator)
        await run.close()
    }

    @Test func withVoiceOverOpeningAsks() async {
        let world = World.mac()
        world.isVoiceOverOn.setValue(true)
        let run = ActRun.on(world)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.until("the step") { run.warnings != nil }
        #expect(run.world.deeds.isEmpty)
        await run.close()
    }

    @Test func aNameInAnotherLanguageIsFine() async {
        let run = ActRun.on(.mac())
        await run.start()
        run.reply(1, Sky.open("计算器"))
        await run.passApp(Self.calculator, 1)
        await run.looked(2)
        #expect(run.outcomes == [.appOpened])
        await run.close()
    }

    /// What was written for the old window must not be done in the new one.
    @Test func nothingElseOfTheReplyIsUsed() async {
        let run = ActRun.on(.mac())
        await run.start()
        run.model.write(lines: Sky.open("Calculator"), World.press(1), World.done)
        await run.passApp(Self.calculator, 1)
        await run.looked(2)
        await run.advance(.seconds(5))
        #expect(run.world.deeds == [Self.calculator] && run.end == nil && run.store.state.generation == 2)
        await run.close()
    }

    @Test func theListOfAppsStaysOnThisMac() async {
        let run = ActRun.on(.mac())
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        await run.looked(2)
        for app in Sky.installed where app.bundleID != "com.apple.calculator" && app.bundleID != "com.apple.Notes" {
            #expect(!(run.sent(1) + run.sent(2)).contains(app.title), "\(app.title)")
        }
        await run.close()
    }

    // MARK: Waiting for the window

    @Test func itWaitsUntilTheAppIsInFrontAndHasAWindow() async {
        let world = World.mac()
        world.onApp.setValue { _ in .opened }
        let run = ActRun.on(world)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        await run.advance(.seconds(2))
        #expect(run.isPerforming && run.world.looks == 1)
        // In front, but still without a window.
        world.front.setValue(Sky.windowless(Sky.calculator))
        await run.advance(.seconds(2))
        #expect(run.isPerforming && run.world.looks == 1)
        world.front.setValue(Sky.calculator)
        await run.looked(2)
        #expect(run.store.state.context == Sky.calculator && run.store.state.hasApp && run.outcomes == [.appOpened])
        await run.close()
    }

    /// Menus such as New may be needed, so the app stays the one the run is in.
    @Test func anAppThatOpensWithoutAWindow() async {
        let world = World.mac()
        world.onApp.setValue { [front = world.front] _ in front.setValue(Sky.windowless(Sky.calculator)); return .opened }
        let run = ActRun.on(world)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        await run.looked(2)
        #expect(run.outcomes == [.appOpened] && !run.store.state.hasApp && run.store.state.context.pid == 77)
        #expect(run.world.contexts.value.first?.pid == 42 && run.world.contexts.value.dropFirst().allSatisfy { $0.pid == 77 })
        #expect(run.model.requests.value.last?.jpeg == nil && !run.sent(2).contains("Rechner"))
        // Asked to open once more, it shows a window.
        world.onApp.setValue { [front = world.front] _ in front.setValue(Sky.calculator); return .opened }
        run.reply(2, Sky.open("Calculator"))
        await run.until("the second preview") { run.isPreviewing && run.shown == ID(2) }
        await run.advance(Feature.followingPreviewTime)
        await run.looked(3)
        #expect(run.store.state.hasApp && run.store.state.context == Sky.calculator && run.sent(3).contains("Rechner"))
        await run.close()
    }

    /// A slow first launch. The window comes only after the step has given up waiting for it.
    @Test func aLateWindowIsStillFound() async {
        let world = World.mac()
        world.onApp.setValue { [front = world.front] _ in front.setValue(Sky.windowless(Sky.calculator)); return .opened }
        let run = ActRun.on(world)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        for _ in 0..<70 { await run.advance(.milliseconds(100)) }
        #expect(run.outcomes == [.appOpened] && run.model.requests.value.count == 1)
        world.front.setValue(Sky.calculator)
        await run.looked(2)
        #expect(run.store.state.hasApp && run.sent(2).contains("Rechner"))
        await run.close()
    }

    /// Opening it once more is worth a try, but not again and again.
    @Test func anAppThatNeverShowsAWindowEndsTheRun() async {
        let world = World.mac()
        world.onApp.setValue { [front = world.front] _ in front.setValue(Sky.windowless(Sky.calculator)); return .opened }
        let run = ActRun.on(world)
        await run.start()
        for request in 1...3 where run.isRunning {
            run.reply(request, Sky.open("Calculator"))
            await run.until("preview \(request)") { run.isPreviewing || !run.isRunning }
            await run.advance(run.previewTime)
            for _ in 0..<120 where run.isRunning && run.model.requests.value.count <= request { await run.advance(.milliseconds(100)) }
        }
        await run.ended(.noProgress)
        #expect(run.outcomes == [.appOpened, .appOpened])
    }

    /// The user went to a third app meanwhile. Nothing is done there.
    @Test func whateverElseIsInFrontIsNotTakenForTheApp() async {
        let world = World.mac()
        world.onApp.setValue { [front = world.front] _ in front.setValue(Sky.textEdit); return .opened }
        let run = ActRun.on(world)
        await run.start()
        run.reply(1, Sky.open("Calculator"))
        await run.passApp(Self.calculator, 1)
        for _ in 0..<60 where run.isRunning { await run.advance(.milliseconds(100)) }
        await run.ended(.blocked(.leftApp))
        #expect(run.store.state.context.pid != 78 && run.model.requests.value.count == 1)
    }

    // MARK: The policy of the app the run is in

    @Test func eachAppHasItsOwnPolicy() async {
        let run = ActRun.on(.mac())
        await run.start()
        run.reply(1, Sky.open("Safari"))
        await run.passApp("open com.apple.Safari", 1)
        await run.looked(2)
        // A browser, so its steps ask although ordinary ones do not.
        run.reply(2, World.press(1))
        await run.until("the step in the browser") { run.warnings != nil }
        #expect(run.warnings == [] && run.shown == ID(2))
        await run.confirm(2, 0)
        await run.looked(3)
        run.reply(3, Sky.open("TextEdit"))
        await run.passApp("open com.apple.TextEdit", 3)
        await run.looked(4)
        run.reply(4, World.press(1))
        await run.pass(4, 0)
        #expect(run.world.performed == ["2.0 One", "4.0 One"])
        await run.close()
    }

    /// Opening loses nothing, so it needs no known app in front.
    @Test(arguments: ["com.apple.Notes", "com.apple.Safari", nil])
    func appStepsRunWithoutAskingWhateverIsInFront(bundleID: String?) {
        for operation in [ScreenGuideOperation.openApp("Calculator"), .quitApp("Calculator")] {
            let step = ScreenGuideStep(
                generation: 1, elementID: 0, operation: operation, facts: ScreenGuideElementFacts(pid: 42, role: "", frame: .zero)
            )
            #expect(ScreenGuideActPolicy.runsUnattended(step, warnings: [], bundleID: bundleID))
        }
    }

    // MARK: Quitting

    @Test func anAppTheUserNamedIsQuit() async {
        let run = ActRun.on(.mac(), goal: "Quit TextEdit and do the sum")
        await run.start()
        run.reply(1, Sky.quit("TextEdit"))
        await run.passApp("quit com.apple.TextEdit", 1)
        await run.looked(2)
        #expect(run.outcomes == [.appQuit] && run.store.state.context == Sky.notes)
        await run.close()
    }

    @Test func aLaterMessageCanNameTheAppToQuit() async {
        let run = ActRun.on(.mac())
        await run.start()
        await run.store.send(.heard("then quit TextEdit"))
        await run.asked(2)
        run.reply(2, Sky.quit("TextEdit"))
        await run.passApp("quit com.apple.TextEdit", 2)
        #expect(run.world.deeds == ["quit com.apple.TextEdit"])
        await run.close()
    }

    /// The open microphone heard a message of this run. Everything but quitting goes on without asking.
    @Test func afterAnOverheardMessageQuittingAsks() async {
        let run = ActRun.on(.mac(), goal: "Quit TextEdit and do the sum") { $0.quitsByHand = true }
        await run.start()
        run.reply(1, Sky.quit("TextEdit"))
        await run.until("the question") { run.store.state.isWaiting }
        await run.advance(ScreenGuideActFeature.previewTime)
        #expect(run.store.state.isWaiting && run.world.deeds.isEmpty)
        await run.store.send(.confirmTapped(ID(1)))
        await run.until("the quitting") { run.world.deeds == ["quit com.apple.TextEdit"] }
        await run.looked(2)
        run.reply(2, Sky.open("Calculator"))
        await run.passApp("open com.apple.calculator", 2)
        await run.close()
    }

    /// Finder is named by the user, but never quits.
    @Test(arguments: [("Do the sum", "TextEdit"), ("Quit TextEdit", "Notes"), ("Quit Finder", "Finder")])
    func noOtherAppIsQuit(goal: String, name: String) async {
        let run = ActRun.on(.mac(), goal: goal)
        await run.start()
        run.reply(1, Sky.quit(name))
        await run.until("the preview") { run.isPreviewing || run.world.looks > 1 }
        await run.advance(Feature.previewTime)
        await run.looked(2)
        #expect(run.world.deeds.isEmpty && run.outcomes.count == 1 && !run.outcomes.contains(.appQuit))
        await run.close()
    }

    /// The run is in the app that quits, so it goes on in what is in front then.
    @Test func afterQuittingTheCurrentAppTheRunIsInTheNextOne() async {
        let world = World.mac()
        world.onApp.setValue { [front = world.front] _ in front.setValue(Sky.textEdit); return .didQuit }
        let run = ActRun.on(world, goal: "Quit Notes")
        await run.start()
        run.reply(1, Sky.quit("Notes"))
        await run.passApp("quit com.apple.Notes", 1)
        await run.looked(2)
        #expect(run.outcomes == [.appQuit] && run.store.state.context == Sky.textEdit)
        await run.close()
    }

    /// It may be asking about unsaved changes.
    @Test func anAppThatIsStillOpenHasNotQuit() async {
        let world = World.mac()
        world.onApp.setValue { _ in .stillOpen }
        let run = ActRun.on(world, goal: "Quit TextEdit")
        await run.start()
        run.reply(1, Sky.quit("TextEdit"))
        await run.passApp("quit com.apple.TextEdit", 1)
        await run.looked(2)
        #expect(run.outcomes == [.unconfirmed])
        await run.close()
    }
}
