import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Opening and quitting without a model.
@MainActor
struct ScreenGuideInstantAppTests {
    private nonisolated static let earlier = ScreenGuideTurn(question: "What is this?", answer: "A note", destinationID: "claude")

    @Test(arguments: [
        ("打开微信", "wechat"), ("Open Safari.", "safari"), ("  Word öffnen ", "word"), ("打開企業微信", "wework"), ("open the App Store", "appstore"),
        ("open the Safari app", "safari"), ("Safari'yi aç", "safari"), ("open Finder", "finder"),
    ])
    func openingNeedsNoModel(question: String, id: String) async throws {
        let world = InstantWorld(), panel = InstantPanel(world)
        let app = try #require(AppFixture.all.first { $0.id == id })
        await panel.submit(question)
        #expect(panel.state.phase == .thinking && panel.state.request == 1)
        await panel.finished()
        #expect(panel.state.phase == .instant("") && !panel.state.isBusy)
        #expect(panel.result == .init(.opened, title: app.title))
        #expect(world.deeds == ["open \(id)"])
        #expect(world.spoken.value == [ScreenGuideAppReport.text(.init(.opened, title: app.title))])
        #expect(panel.state.act == nil && panel.state.teach == nil && panel.state.plan == nil && panel.state.highlight == nil)
        panel.expectNoModel()
        await panel.close()
    }

    @Test func quittingAsksAsBefore() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        await panel.submit("quit Safari")
        await panel.until("the question") { panel.state.app?.stage == .confirming(AppFixture.safari) }
        #expect(panel.state.phase == .instant(""))
        // Return in the question field, and a click that is too early.
        await panel.store.send(.submitTapped)
        await panel.store.send(.app(.confirmTapped))
        #expect(panel.state.app?.stage == .confirming(AppFixture.safari))
        await panel.armed()
        #expect(world.deeds.isEmpty)
        await panel.store.send(.app(.confirmTapped))
        await panel.finished()
        #expect(panel.result == .init(.didQuit, title: "Safari") && world.deeds == ["quit safari"])
        panel.expectNoModel()
        await panel.close()
    }

    @Test func decliningQuitsNothing() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        await panel.submit("退出 Safari")
        await panel.armed()
        await panel.store.send(.app(.declineTapped))
        #expect(panel.state.app == nil && world.deeds.isEmpty)
        await panel.close()
    }

    /// The same setting as for steps.
    @Test(arguments: [true, false])
    func quittingWithoutAsking(allowsAct: Bool) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.skipsConfirming.setValue(true)
        world.allowsAct.setValue(allowsAct)
        await panel.submit("quit Safari")
        if allowsAct {
            await panel.finished()
            #expect(world.deeds == ["quit safari"])
        } else {
            await panel.armed()
            #expect(world.deeds.isEmpty)
        }
        await panel.close()
    }

    @Test(arguments: [
        ("quit Xcode", ScreenGuideAppResult(.notRunning, title: "Xcode")), ("quit Finder", .init(.cannotQuit, title: "Finder")),
    ])
    func whatCannotQuitIsToldAtOnce(question: String, result: ScreenGuideAppResult) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        await panel.submit(question)
        await panel.finished()
        #expect(panel.result == result && panel.state.phase == .instant("") && world.deeds.isEmpty)
        panel.expectNoModel()
        await panel.close()
    }

    /// Not even when another app with that word in its name is running.
    @Test func anotherAppNeverTakesThePlaceOfOneThatIsNotRunning() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.apps.setValue([AppFixture.app("m", "Music"), AppFixture.app("a", "Amazon Music", pid: 9)])
        await panel.submit("quit Music")
        await panel.finished()
        #expect(panel.result == .init(.notRunning, title: "Music") && world.deeds.isEmpty)
        await panel.close()
    }

    /// Both are called the same, but only the first has the name that was said.
    @Test func anotherAppWithTheSameTitleNeverTakesItsPlace() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.skipsConfirming.setValue(true)
        world.apps.setValue([AppFixture.app("a", "Calendar", "日历"), AppFixture.app("b", "Calendar", pid: 9)])
        await panel.submit("退出日历")
        await panel.finished()
        #expect(panel.result == .init(.notRunning, title: "Calendar") && world.deeds.isEmpty)
        await panel.close()
    }

    /// This can also mean the playback or the call.
    @Test(arguments: [("結束音樂", "com.apple.Music"), ("beende Musik", "com.apple.Music"), ("電話を終了して", "com.apple.mobilephone")])
    func endingAnActivityIsAsked(question: String, id: String) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.skipsConfirming.setValue(true)
        world.apps.setValue([AppFixture.app(id, "App", "音樂", "Musik", "電話", pid: 3)])
        await panel.submit(question)
        await panel.expectAsked(question)
        #expect(world.deeds.isEmpty)
    }

    @Test(arguments: [
        "What is this?", "How do I open Safari", "怎么打开 Safari", "不要打开 Safari", "open Safari?", "close Safari", "关闭 Safari",
        "open Notes and write hello", "打开微信，写一条消息",
        // Commands, but not for exactly one app.
        "open Photoshop", "quit Photoshop", "open Canary", "open Nothing", "open Safari window", "打开微信读书",
    ])
    func whateverIsNotCertainIsAsked(question: String) async {
        let panel = InstantPanel()
        await panel.submit(" \(question) ")
        await panel.expectAsked(question)
    }

    /// The app is there, but the words may mean the switch.
    @Test(arguments: [
        ("open Dark Mode", true), ("打开深色模式", true), ("open night shift", true), ("打开夜览", true), ("open Dark Mode", false), ("打开夜览", false),
    ])
    func aNameThatIsAlsoASwitchIsAsked(question: String, allowsSwitches: Bool) async {
        let world = InstantWorld(), panel = InstantPanel(world)
        let dark = ScreenGuideSwitch(id: "darkMode", modelName: "Dark Mode", title: "深色模式")
        world.offered.setValue([dark])
        // Not on this Mac, so it is not offered.
        world.known.setValue([dark, ScreenGuideSwitch(id: "nightShift", modelName: "Night Shift", title: "夜览")])
        world.allowsSwitches.setValue(allowsSwitches)
        world.apps.setValue([AppFixture.app("dark", "Dark Mode", "深色模式"), AppFixture.app("night", "Night Shift", "夜览")])
        await panel.submit(question)
        await panel.expectAsked(question)
    }

    @Test func withoutTheSettingNoAppIsLookedUp() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.allowsApps.setValue(false)
        await panel.submit("open Safari")
        await panel.expectAsked("open Safari")
        #expect(!world.has("apps"))
    }

    @Test func theSettingIsCheckedAgainRightBefore() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        await panel.submit("quit Safari")
        await panel.armed()
        world.allowsApps.setValue(false)
        await panel.store.send(.app(.confirmTapped))
        await panel.finished()
        #expect(panel.result == .init(.turnedOff) && world.deeds.isEmpty)
        await panel.close()
    }

    /// Consent and the model are still checked first, as for every question.
    @Test func withoutConsentNothingIsLookedUp() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        world.hasConsent.setValue(false)
        await panel.submit("open Safari")
        await panel.settle()
        #expect(panel.state.phase == .needsConsent(InstantWorld.model) && world.calls.value.isEmpty)
        await panel.close()
    }

    @Test func earlierTurnsStayAndTheCommandIsNotOne() async {
        let world = InstantWorld(), panel = InstantPanel(world, turns: [Self.earlier])
        await panel.submit("open Safari")
        await panel.finished()
        #expect(panel.state.turns == [Self.earlier])
        await panel.store.send(.askAgainTapped)
        await panel.submit("What is that?")
        await panel.until("the answer") { panel.state.phase.answer == "From the model" }
        #expect(panel.state.turns.map(\.question) == ["What is this?", "What is that?"])
        #expect(world.requests.value.first?.prompt.contains("open Safari") == false)
        await panel.close()
    }

    @Test func aSlipOfTheTalkKeyKeepsTheResult() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        await panel.submit("open Safari")
        await panel.finished()
        await panel.store.send(.voice(.pressed(ActFixture.context)))
        #expect(panel.state.phase.isListening)
        await panel.store.send(.voice(.released))
        await panel.settle()
        #expect(panel.state.phase == .instant("") && panel.result == .init(.opened, title: "Safari"))
        #expect(world.deeds == ["open safari"])
        await panel.close()
    }

    @Test func aSlipOfTheTalkKeyBringsTheOfferBackUnarmed() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        await panel.submit("quit Safari")
        await panel.armed()
        await panel.store.send(.voice(.pressed(ActFixture.context)))
        await panel.store.send(.app(.confirmTapped))
        await panel.store.send(.voice(.released))
        #expect(panel.state.phase == .instant("") && panel.state.app?.isArmed == false)
        await panel.store.send(.app(.confirmTapped))
        #expect(world.deeds.isEmpty)
        await panel.armed()
        await panel.store.send(.app(.confirmTapped))
        await panel.finished()
        #expect(world.deeds == ["quit safari"])
        await panel.close()
    }

    @Test func askAgainIsAboutWhatIsInFrontNow() async {
        let world = InstantWorld(), panel = InstantPanel(world)
        await panel.submit("open Safari")
        await panel.finished()
        world.front.setValue(InstantWorld.safari)
        await panel.store.send(.askAgainTapped)
        await panel.until("the new window") { panel.state.context == InstantWorld.safari }
        #expect(panel.state.phase == .asking && panel.state.app == nil && panel.state.question.isEmpty)
        await panel.close()
    }

    /// The end of a permission request can come at any time.
    @Test func retryingChangesNothing() async {
        let panel = InstantPanel()
        await panel.submit("open Safari")
        await panel.finished()
        await panel.store.send(.retryTapped)
        #expect(panel.state.phase == .instant("") && panel.result != nil)
        await panel.close()
    }
}

/// The list of apps, or what follows from it, arrives when it is no longer wanted.
@MainActor
struct ScreenGuideInstantLateTests {
    private func waiting(_ world: InstantWorld, _ question: String = "open Safari") async -> (InstantPanel, InstantGate) {
        let gate = world.hold(.apps), panel = InstantPanel(world)
        await panel.submit(question)
        await panel.until("the list") { world.has("apps") }
        return (panel, gate)
    }

    private nonisolated static let opening = ScreenGuideAppFeature.State(operation: .open, stage: .matched([AppFixture.safari]))

    /// What an effect that ignored its cancellation would still send.
    private func expectNothingFromTheFirstQuestion(_ panel: InstantPanel, _ gate: InstantGate) async {
        let before = panel.state
        gate.open()
        await panel.store.send(.instant(1, "", Self.opening))
        await panel.store.send(.instant(1, "Scrolled", nil))
        await panel.store.send(.notInstant(1))
        await panel.settle()
        #expect(panel.state == before)
        #expect(panel.world.deeds.isEmpty && panel.world.requests.value.isEmpty && !panel.world.has("capture"))
        await panel.close()
    }

    @Test func afterDismissal() async {
        let (panel, gate) = await waiting(InstantWorld())
        await panel.store.send(.dismissTapped)
        #expect(panel.state.context == nil)
        await expectNothingFromTheFirstQuestion(panel, gate)
    }

    @Test func afterThePanelWasOpenedAgain() async {
        let (panel, gate) = await waiting(InstantWorld())
        await panel.store.send(.dismissTapped)
        await panel.store.send(.invoked(ActFixture.context))
        #expect(panel.state.phase == .asking)
        await expectNothingFromTheFirstQuestion(panel, gate)
    }

    @Test func afterANewQuestion() async {
        let world = InstantWorld()
        let (panel, gate) = await waiting(world)
        await panel.store.send(.askAgainTapped)
        // The second one waits too, so that its own result cannot be mistaken for the first.
        let second = world.hold(.apps)
        await panel.submit("quit Safari")
        await panel.until("the second list") { world.count("apps") == 2 }
        #expect(panel.state.request == 2 && panel.state.phase == .thinking)
        await expectNothingFromTheFirstQuestion(panel, gate)
        second.open()
    }

    @Test func afterASlipOfTheTalkKey() async {
        let (panel, gate) = await waiting(InstantWorld())
        await panel.store.send(.voice(.pressed(ActFixture.context)))
        await panel.store.send(.voice(.released))
        #expect(panel.state.phase == .asking)
        await expectNothingFromTheFirstQuestion(panel, gate)
    }

    /// A result counts once, also when it comes twice.
    @Test func afterItWasAnswered() async {
        let world = InstantWorld()
        let (panel, gate) = await waiting(world)
        gate.open()
        await panel.finished()
        let before = panel.state
        await panel.store.send(.instant(1, "", Self.opening))
        await panel.store.send(.notInstant(1))
        await panel.settle()
        #expect(panel.state == before && world.deeds == ["open safari"] && world.requests.value.isEmpty)
        await panel.close()
    }

    /// Whoever unlocks the Mac may not be the one who asked.
    @Test(arguments: ["open Safari", "quit Safari"])
    func afterTheLockScreenNothingOpensOrQuits(question: String) async {
        let world = InstantWorld()
        world.skipsConfirming.setValue(true)
        let (panel, gate) = await waiting(world, question)
        await panel.store.send(.voice(.interrupted))
        gate.open()
        await panel.finished()
        #expect(panel.result == .init(.interrupted) && panel.state.phase == .instant(""))
        #expect(world.deeds.isEmpty && world.spoken.value.isEmpty)
        panel.expectNoModel()
        await panel.close()
    }

    @Test func afterTheLockScreenNothingIsAsked() async {
        let world = InstantWorld()
        let (panel, gate) = await waiting(world, "open Nothing")
        await panel.store.send(.voice(.interrupted))
        gate.open()
        await panel.until("the question field") { panel.state.phase == .asking }
        await panel.settle()
        #expect(panel.state.context != nil && panel.state.app == nil && world.deeds.isEmpty)
        panel.expectNoModel()
        await panel.close()
    }

    /// The next question of the same panel is a new one.
    @Test func theLockScreenDoesNotOutliveItsQuestion() async {
        let world = InstantWorld()
        let (panel, gate) = await waiting(world, "open Nothing")
        await panel.store.send(.voice(.interrupted))
        gate.open()
        await panel.until("the question field") { panel.state.phase == .asking }
        await panel.submit("open Safari")
        await panel.finished()
        #expect(panel.result == .init(.opened, title: "Safari") && world.deeds == ["open safari"])
        await panel.close()
    }
}
