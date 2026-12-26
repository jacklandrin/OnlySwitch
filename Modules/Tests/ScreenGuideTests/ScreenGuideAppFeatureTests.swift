import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

struct ScreenGuideAppRequestTests {
    private func app(_ json: String) throws -> ScreenGuideAppRequest? {
        try ScreenGuideReplyParser.parse(#"{"answer":"A","app":\#(json)}"#).app
    }

    @Test func aRequestIsParsed() throws {
        #expect(try app(#"{"action":"open","name":"微信"}"#) == .init(operation: .open, name: "微信"))
        #expect(try app(#"{"action":"quit","name":" Safari "}"#) == .init(operation: .quit, name: "Safari"))
        #expect(try ScreenGuideReplyParser.parse(#"{"answer":"A"}"#).app == nil)
    }

    @Test(arguments: [
        #"{"action":"kill","name":"Safari"}"#, #"{"action":"Open","name":"Safari"}"#, #"{"action":"open"}"#, #"{"name":"Safari"}"#,
        #"{"action":"open","name":""}"#, #"{"action":"open","name":" \n"}"#, #"{"action":"open","name":["Safari","Mail"]}"#,
        #"[{"action":"open","name":"Safari"}]"#, #""Safari""#, "true", "null", #"{"action":"open","name":"\#(String(repeating: "a", count: 101))"}"#,
    ])
    func malformedRequestsAreIgnored(json: String) throws {
        #expect(try app(json) == nil)
        #expect(try ScreenGuideReplyParser.parse(#"{"answer":"A","app":\#(json)}"#).answer == "A")
    }

    @Test func thePromptMentionsAppsOnlyWhenTheFeatureIsOn() {
        let on = ScreenGuidePrompt.systemInstructions(canUseApps: true)
        #expect(on.contains(#""app": {"action": "open""#) && on.contains("quit"))
        #expect(!ScreenGuidePrompt.systemInstructions(canAct: true, canTeach: true).contains(#""app""#))
    }
}

/// From the question through the model's reply to the result, with a made-up Mac.
@MainActor
struct ScreenGuideAppFeatureTests {
    private final class World: Sendable {
        let apps = LockIsolated(AppFixture.all)
        let calls = LockIsolated<[String]>([])
        let spoken = LockIsolated<[String]>([])
        let isAllowed = LockIsolated(true)
        let allowsAct = LockIsolated(false)
        let isUnattended = LockIsolated(false)
        let isVoiceOverOn = LockIsolated(false)
        let quitOutcome = LockIsolated(ScreenGuideAppOutcome.didQuit)
    }

    private nonisolated static let destination = ScreenGuideDestination(id: "claude", displayName: "Claude")

    private func makeStore(
        _ world: World, clock: TestClock<Duration> = TestClock(), question: String, reply: String,
        _ configure: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<ScreenGuideFeature> {
        var state = ScreenGuideFeature.State()
        state.context = ActFixture.context
        // With a question mark it is never an instant command, so the model is asked. ScreenGuideInstantAppTests has the others.
        state.question = "\(question)?"
        let store = TestStore(initialState: state) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideModel.destination = { Self.destination }
            $0.screenGuideModel.stream = answering { _ in reply }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speaksReplies = { true }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { world.isAllowed.value }
            $0.screenGuidePreferences.allowsAct = { world.allowsAct.value }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.actsWithoutConfirming = { world.isUnattended.value }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.hasAccessibility = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame) }
            $0.screenGuideScreen.windowFrame = { _ in ActFixture.frame }
            $0.screenGuideAct.isAvailable = { _ in true }
            $0.screenGuideSpeaker.isVoiceOverOn = { world.isVoiceOverOn.value }
            $0.screenGuideSpeaker.speak = { text in world.spoken.withValue { $0.append(text) } }
            $0.screenGuideSpeaker.read = { _, sentences in for await _ in sentences {} }
            $0.screenGuideVoice.microphone = { .denied }
            $0.screenGuideApps.candidates = { world.apps.value }
            $0.screenGuideApps.open = { app in world.calls.withValue { $0.append("open \(app.id)") }; return .opened }
            $0.screenGuideApps.quit = { app in world.calls.withValue { $0.append("quit \(app.id)") }; return world.quitOutcome.value }
            configure(&$0)
        }
        store.exhaustivity = .off
        return store
    }

    private nonisolated static func reply(_ operation: String, _ name: String, more: String = "") -> String {
        #"{"answer":"OK","app":{"action":"\#(operation)","name":"\#(name)"}\#(more)}"#
    }

    private func ask(_ store: TestStoreOf<ScreenGuideFeature>) async {
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        await store.receive(\.app.appeared)
    }

    private func arm(_ store: TestStoreOf<ScreenGuideFeature>, _ clock: TestClock<Duration>) async {
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.app.armed)
    }

    private func result(_ store: TestStoreOf<ScreenGuideFeature>) -> ScreenGuideAppResult? {
        if case let .finished(result) = store.state.app?.stage { result } else { nil }
    }

    @Test func openingRunsAtOnceAndTellsTheRealResult() async {
        let world = World()
        let store = makeStore(world, question: "打开微信", reply: Self.reply("open", "微信")) {
            $0.screenGuideModel.stream = answering { request in
                // Neither the list nor any name but the user's own words leaves the Mac.
                #expect(request.systemInstructions == ScreenGuidePrompt.systemInstructions(canTeach: true, canUseApps: true))
                #expect(!request.prompt.contains("Safari") && !request.prompt.contains("wechat"))
                return Self.reply("open", "微信")
            }
        }
        await ask(store)
        await store.receive(\.app.performed)
        #expect(result(store) == .init(.opened, title: "WeChat") && !store.state.isBusy)
        await store.finish()
        #expect(world.calls.value == ["open wechat"])
        #expect(world.spoken.value == [ScreenGuideAppReport.text(.init(.opened, title: "WeChat"))])
        await store.send(.app(.appeared))
        await store.send(.app(.confirmTapped))
        #expect(world.calls.value == ["open wechat"])
    }

    @Test func aFailureIsNotCalledASuccess() async {
        let store = makeStore(World(), question: "open Safari", reply: Self.reply("open", "Safari")) {
            $0.screenGuideApps.open = { _ in .openFailed }
        }
        await ask(store)
        await store.receive(\.app.performed)
        #expect(result(store) == .init(.openFailed, title: "Safari"))
    }

    @Test func quittingAsksOnceAndReturnDoesNotAnswer() async {
        let world = World(), clock = TestClock()
        let gate = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(world, clock: clock, question: "退出音乐", reply: Self.reply("quit", "音乐")) {
            $0.screenGuideApps.quit = { app in
                world.calls.withValue { $0.append("quit \(app.id)") }
                for await _ in gate.stream { break }
                return .didQuit
            }
        }
        await ask(store)
        #expect(store.state.app?.stage == .confirming(AppFixture.music))
        await store.send(.app(.confirmTapped))
        await store.send(.submitTapped)
        #expect(store.state.app?.stage == .confirming(AppFixture.music))
        await arm(store, clock)
        await store.send(.submitTapped)
        #expect(world.calls.value.isEmpty)
        await store.send(.app(.confirmTapped))
        await store.send(.app(.confirmTapped))
        gate.continuation.yield()
        await store.receive(\.app.performed)
        #expect(world.calls.value == ["quit music"])
        #expect(result(store) == .init(.didQuit, title: "Music"))
        await store.finish()
    }

    @Test func anAppThatAsksAboutUnsavedWorkIsStillOpen() async {
        let world = World(), clock = TestClock()
        world.quitOutcome.setValue(.stillOpen)
        let store = makeStore(world, clock: clock, question: "quit Word", reply: Self.reply("quit", "Word"))
        await ask(store)
        await arm(store, clock)
        await store.send(.app(.confirmTapped))
        await store.receive(\.app.performed)
        #expect(result(store) == .init(.stillOpen, title: "Microsoft Word"))
    }

    @Test func decliningQuitsNothing() async {
        let world = World()
        let store = makeStore(world, question: "quit Safari", reply: Self.reply("quit", "Safari"))
        await ask(store)
        await store.send(.app(.declineTapped))
        #expect(store.state.app == nil && world.calls.value.isEmpty)
        await store.finish()
    }

    /// The same setting as for steps: it counts only while Act is on, and never with VoiceOver.
    @Test(arguments: [(true, true, false, true), (true, false, false, false), (false, true, false, false), (true, true, true, false)])
    func quittingWithoutAsking(isUnattended: Bool, allowsAct: Bool, isVoiceOverOn: Bool, runs: Bool) async {
        let world = World()
        world.isUnattended.setValue(isUnattended)
        world.allowsAct.setValue(allowsAct)
        world.isVoiceOverOn.setValue(isVoiceOverOn)
        let store = makeStore(world, question: "quit Safari", reply: Self.reply("quit", "Safari"))
        await ask(store)
        if runs {
            await store.receive(\.app.performed)
            #expect(world.calls.value == ["quit safari"])
        } else {
            #expect(store.state.app?.stage == .confirming(AppFixture.safari) && world.calls.value.isEmpty)
        }
        await store.skipInFlightEffects(strict: false)
    }

    @Test func severalMatchesAreAChoice() async {
        let world = World(), clock = TestClock()
        let gate = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(world, clock: clock, question: "open Photoshop", reply: Self.reply("open", "Photoshop")) {
            $0.screenGuideApps.open = { app in
                world.calls.withValue { $0.append("open \(app.id)") }
                for await _ in gate.stream { break }
                return .opened
            }
        }
        await ask(store)
        #expect(store.state.app?.stage == .choosing([AppFixture.photoshop25, AppFixture.photoshop26]))
        await store.send(.app(.chooseTapped("ps26")))
        #expect(world.calls.value.isEmpty)
        await arm(store, clock)
        await store.send(.app(.chooseTapped("safari")))
        #expect(world.calls.value.isEmpty)
        await store.send(.app(.chooseTapped("ps26")))
        await store.send(.app(.chooseTapped("ps25")))
        gate.continuation.yield()
        await store.receive(\.app.performed)
        #expect(world.calls.value == ["open ps26"])
        await store.finish()
    }

    @Test func aChosenAppIsStillConfirmedBeforeItQuits() async {
        let world = World(), clock = TestClock()
        world.apps.setValue([AppFixture.app("a", "Painter Plus 1", pid: 8), AppFixture.app("b", "Painter Plus 2", pid: 9)])
        let store = makeStore(world, clock: clock, question: "quit Painter", reply: Self.reply("quit", "Painter"))
        await ask(store)
        await arm(store, clock)
        await store.send(.app(.chooseTapped("b")))
        #expect(store.state.app?.stage == .confirming(world.apps.value[1]) && store.state.app?.isArmed == false)
        await store.send(.app(.confirmTapped))
        #expect(world.calls.value.isEmpty)
        await arm(store, clock)
        await store.send(.app(.confirmTapped))
        await store.receive(\.app.performed)
        #expect(world.calls.value == ["quit b"])
        await store.finish()
    }

    /// A page or an earlier turn may make the model name any app. Only the question counts.
    @Test(arguments: ["open", "quit"])
    func anAppTheQuestionDoesNotNameIsNeverTouched(operation: String) async {
        let world = World()
        world.isUnattended.setValue(true)
        world.allowsAct.setValue(true)
        let store = makeStore(world, question: "What is this?", reply: Self.reply(operation, "Terminal"))
        store.dependencies.screenGuidePreferences.allowsAct = { true }
        await ask(store)
        #expect(result(store) == .init(.notFound))
        await store.finish()
        #expect(world.calls.value.isEmpty)
        #expect(world.spoken.value == [ScreenGuideAppReport.text(.init(.notFound))])
    }

    @Test func anEarlierTurnCannotNameTheApp() async {
        let world = World()
        let store = makeStore(world, question: "close it", reply: Self.reply("quit", "Safari"))
        await store.send(.askAgainTapped)
        await store.send(.binding(.set(\.question, "open Safari?")))
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        await store.send(.askAgainTapped)
        await store.send(.binding(.set(\.question, "close it")))
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        #expect(result(store) == .init(.notFound))
        #expect(world.calls.value.isEmpty)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func anAppRequestAloneWinsOverALessonButNotOverSwitches() async {
        let world = World()
        world.allowsAct.setValue(true)
        let more = #","teach":true,"target":{"label":"OK"}"#
        let store = makeStore(world, question: "quit Safari", reply: Self.reply("quit", "Safari", more: more))
        await ask(store)
        #expect(store.state.act == nil && store.state.teach == nil && store.state.highlight == nil && store.state.app != nil)
        await store.skipInFlightEffects(strict: false)

        let actions = #","actions":[{"id":"darkMode","on":true}]"#
        let both = makeStore(world, question: "open Safari", reply: Self.reply("open", "Safari", more: actions)) {
            $0.screenGuidePreferences.allowsSwitchControl = { true }
            $0.screenGuideSwitches.offered = { [ScreenGuideSwitch(id: "darkMode", modelName: "Dark Mode", title: "Dark Mode")] }
        }
        await both.send(.submitTapped)
        await both.receive(\.resolved)
        #expect(both.state.plan != nil && both.state.app == nil && world.calls.value.isEmpty)
        await both.skipInFlightEffects(strict: false)
    }

    @Test func withoutTheSettingNothingIsReadOrDone() async {
        let world = World()
        world.isAllowed.setValue(false)
        let store = makeStore(world, question: "open Safari", reply: Self.reply("open", "Safari")) {
            $0.screenGuideApps.candidates = { Issue.record("Must not be read"); return [] }
            $0.screenGuideModel.stream = answering { request in
                #expect(!request.systemInstructions.contains(#""app""#))
                return Self.reply("open", "Safari")
            }
        }
        await store.send(.submitTapped)
        await store.receive(\.resolved)
        #expect(store.state.app == nil && store.state.phase == .answered("OK"))
        await store.finish()
    }

    @Test func theSettingIsCheckedAgainRightBefore() async {
        let world = World(), clock = TestClock()
        let store = makeStore(world, clock: clock, question: "quit Safari", reply: Self.reply("quit", "Safari"))
        await ask(store)
        await arm(store, clock)
        world.isAllowed.setValue(false)
        await store.send(.app(.confirmTapped))
        #expect(result(store) == .init(.turnedOff) && world.calls.value.isEmpty)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func aStaleReplyDoesNothing() async {
        let world = World()
        let store = makeStore(world, question: "open Safari", reply: Self.reply("open", "Safari")) {
            $0.screenGuideModel.stream = answering { _ in try await Task.never() }
        }
        let asked = ScreenGuideFeature.Asked(question: "open Safari", context: ActFixture.context, destinationID: "claude")
        let resolution = ScreenGuideFeature.Resolution(answer: "OK", app: .init(operation: .open, stage: .matched([AppFixture.safari])))
        await store.send(.submitTapped)
        await store.send(.dismissTapped)
        await store.send(.resolved(1, asked, resolution))
        #expect(store.state.app == nil)
        await store.send(.invoked(ActFixture.context))
        await store.send(.binding(.set(\.question, "What is this?")))
        await store.send(.submitTapped)
        await store.send(.resolved(1, asked, resolution))
        #expect(store.state.app == nil && store.state.phase == .thinking && world.calls.value.isEmpty)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func aReplyThatArrivesAfterLockingOpensNothing() async {
        let world = World()
        let gate = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(world, question: "open Safari", reply: "") {
            $0.screenGuideModel.stream = answering { _ in
                for await _ in gate.stream { break }
                return Self.reply("open", "Safari")
            }
        }
        await store.send(.submitTapped)
        await store.send(.voice(.interrupted))
        gate.continuation.yield()
        await store.receive(\.resolved)
        await store.receive(\.app.appeared)
        #expect(result(store) == .init(.interrupted))
        await store.finish()
        #expect(world.calls.value.isEmpty && world.spoken.value.isEmpty)
    }

    @Test func lockingTakesAConfirmationAway() async {
        let world = World(), clock = TestClock()
        let store = makeStore(world, clock: clock, question: "quit Safari", reply: Self.reply("quit", "Safari"))
        await ask(store)
        await arm(store, clock)
        await store.send(.voice(.interrupted))
        await store.receive(\.app.interrupted)
        #expect(result(store) == .init(.interrupted))
        await store.send(.app(.confirmTapped))
        await store.finish()
        #expect(world.calls.value.isEmpty && world.spoken.value.isEmpty)
    }

    @Test func lockingWhileAnAppQuitsKeepsTheResultSilent() async {
        let world = World()
        world.isUnattended.setValue(true)
        world.allowsAct.setValue(true)
        let gate = AsyncStream.makeStream(of: Void.self)
        let store = makeStore(world, question: "quit Safari", reply: Self.reply("quit", "Safari")) {
            $0.screenGuideApps.quit = { _ in for await _ in gate.stream { break }; return .didQuit }
        }
        await ask(store)
        #expect(store.state.isBusy)
        await store.send(.voice(.interrupted))
        await store.receive(\.app.interrupted)
        gate.continuation.yield()
        await store.receive(\.app.performed)
        #expect(result(store) == .init(.didQuit, title: "Safari"))
        await store.finish()
        #expect(world.spoken.value.isEmpty)
    }

    @Test func nothingElseStartsWhileAnAppQuitsAndDismissingLeavesNothingBehind() async {
        let world = World()
        world.isUnattended.setValue(true)
        world.allowsAct.setValue(true)
        let store = makeStore(world, question: "quit Safari", reply: Self.reply("quit", "Safari")) {
            $0.screenGuideApps.quit = { _ in try? await Task.never(); return .didQuit }
        }
        await ask(store)
        await store.send(.askAgainTapped)
        await store.send(.voice(.pressed(ActFixture.context)))
        #expect(store.state.app?.stage == .running(AppFixture.safari))
        await store.send(.dismissTapped)
        #expect(store.state.app == nil && store.state.context == nil)
        await store.finish()
        #expect(world.spoken.value.isEmpty)
    }

    @Test func anAppThatNeverAnswersDoesNotBlockThePanel() async {
        let clock = TestClock()
        let store = makeStore(World(), clock: clock, question: "open Safari", reply: Self.reply("open", "Safari")) {
            $0.screenGuideApps.open = { _ in try? await Task.never(); return .opened }
        }
        await ask(store)
        await clock.advance(by: ScreenGuideAppFeature.workLimit)
        await store.receive(\.app.outOfTime)
        #expect(result(store) == .init(.openUnconfirmed, title: "Safari") && !store.state.isBusy)
        await store.finish()
    }

    @Test func aSlipOfTheTalkKeyBringsTheConfirmationBackUnarmed() async {
        let world = World(), clock = TestClock()
        let store = makeStore(world, clock: clock, question: "quit Safari", reply: Self.reply("quit", "Safari")) {
            $0.screenGuideVoice.microphone = { .allowed }
            $0.screenGuidePreferences.allowsOpenListening = { false }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuideVoice.readiness = { _ in try? await Task.never(); return .unsupported }
        }
        await ask(store)
        await arm(store, clock)
        await store.send(.voice(.pressed(ActFixture.context)))
        #expect(store.state.app?.isArmed == false)
        await store.send(.app(.confirmTapped))
        await store.send(.voice(.released))
        await store.receive(\.app.appeared)
        await store.send(.app(.confirmTapped))
        #expect(world.calls.value.isEmpty)
        await arm(store, clock)
        #expect(store.state.app?.stage == .confirming(AppFixture.safari) && store.state.app?.isArmed == true)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func voiceOverIsNotTalkedOver() async {
        let world = World()
        world.isVoiceOverOn.setValue(true)
        let store = makeStore(world, question: "open Safari", reply: Self.reply("open", "Safari"))
        await ask(store)
        await store.receive(\.app.performed)
        await store.finish()
        #expect(world.spoken.value.isEmpty)
        #expect(store.state.app.flatMap(ScreenGuideAppReport.announcement) == ScreenGuideAppReport.text(.init(.opened, title: "Safari")))
    }

    /// The app that was opened is in front now, and the next question is about it.
    @Test func theNextQuestionIsAboutTheNewFrontWindow() async {
        let safari = ScreenGuideContext(pid: 77, appName: "Safari", windowID: 70, displayID: 1, bundleID: "com.apple.Safari")
        let desktop = ScreenGuideContext(pid: 7, appName: "Finder", windowID: nil, displayID: 1)
        let front = LockIsolated(desktop)
        let store = makeStore(World(), question: "open Safari", reply: Self.reply("open", "Safari")) {
            $0.screenGuideScreen.frontContext = { front.value }
        }
        await store.send(.dismissTapped)
        await store.send(.invoked(desktop))
        #expect(store.state.captureScope == .display)
        await store.send(.binding(.set(\.question, "open Safari?")))
        await ask(store)
        await store.receive(\.app.performed)
        front.setValue(safari)
        await store.send(.askAgainTapped)
        await store.receive(\.frontRead)
        #expect(store.state.app == nil && store.state.context == safari && store.state.captureScope == .window)
        await store.finish()
    }
}
