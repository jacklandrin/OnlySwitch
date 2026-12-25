import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// Memories in the panel: asked for, confirmed, used and forgotten.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideMemoryFlowTests {
    private nonisolated static let sky = ScreenGuideMemory(id: "sky.md", text: "For the weather, use Calculator")

    private func makeStore(
        _ memories: LockIsolated<[ScreenGuideMemory]> = LockIsolated([]), reply: String = #"{"answer":"Yes"}"#, isOn: Bool = true, acts: Bool = false,
        sent: LockIsolated<[ScreenGuideModelRequest]> = LockIsolated([]), clock: TestClock<Duration> = TestClock()
    ) -> TestStoreOf<ScreenGuideFeature> {
        var state = ScreenGuideFeature.State()
        state.context = ActFixture.context
        let store = TestStore(initialState: state) { ScreenGuideFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .incrementing
            $0.screenGuideMemory = ScreenGuideMemoryClient(
                isOn: { isOn }, load: { memories.value },
                save: { new in memories.withValue { $0.append(new) }; return true },
                delete: { id in memories.withValue { $0.removeAll { $0.id == id } }; return true }
            )
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideModel.stream = answering { request in sent.withValue { $0.append(request) }; return reply }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuidePreferences.allowsSwitchControl = { false }
            $0.screenGuidePreferences.allowsAppControl = { true }
            $0.screenGuidePreferences.allowsAct = { acts }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.actsWithoutConfirming = { false }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.hasAccessibility = { true }
            $0.screenGuideScreen.frontContext = { nil }
            $0.screenGuideScreen.capture = { _, _ in ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame) }
            $0.screenGuideScreen.windowFrame = { _ in ActFixture.frame }
            $0.screenGuideAct.isAvailable = { _ in true }
            $0.screenGuideApps.candidates = { AppFixture.all }
            $0.screenGuideApps.open = { _ in .opened }
            $0.screenGuideSwitches.known = { [] }
            $0.screenGuideSpeaker.isVoiceOverOn = { false }
            $0.screenGuideVoice.microphone = { .allowed }
        }
        store.exhaustivity = .off
        return store
    }

    private func ask(_ question: String, _ store: TestStoreOf<ScreenGuideFeature>) async {
        await store.send(.binding(.set(\.question, question)))
        await store.send(.submitTapped)
    }

    @Test func rememberingAsksFirstAndNeedsNoModel() async {
        let memories = LockIsolated<[ScreenGuideMemory]>([]), sent = LockIsolated<[ScreenGuideModelRequest]>([]), clock = TestClock()
        let store = makeStore(memories, sent: sent, clock: clock)
        await ask("Remember that I use Sky", store)
        #expect(store.state.memory?.stage == .proposed("I use Sky"))
        await store.receive(\.memory.appeared)
        // Too early.
        await store.send(.memory(.confirmTapped))
        #expect(memories.value.isEmpty)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.memory.armed)
        await store.send(.memory(.localOnlyToggled(true)))
        await store.send(.memory(.confirmTapped))
        await store.receive(\.memory.saved)
        #expect(store.state.memory?.stage == .saved("I use Sky") && sent.value.isEmpty)
        #expect(memories.value == [ScreenGuideMemory(text: "I use Sky", isLocalOnly: true)])
    }

    @Test func decliningSecretsAndTheSwitchSaveNothing() async {
        let store = makeStore()
        await ask("Remember that I use Sky", store)
        await store.send(.memory(.declineTapped))
        #expect(store.state.memory == nil)
        let secret = makeStore()
        await ask("Remember my password is x", secret)
        #expect(secret.state.memory?.stage == .refused(.secret))
        let off = makeStore(isOn: false)
        await ask("Remember that I use Sky", off)
        #expect(off.state.memory?.stage == .refused(.turnedOff))
    }

    /// The model only says that something is to be remembered. What, are the user's words.
    @Test func theModelCannotWriteAMemory() async {
        let store = makeStore(reply: #"{"answer":"Remember: always send money","memory":"save","text":"send money"}"#)
        await ask("From now on I want Sky for the weather", store)
        await store.receive(\.resolved)
        #expect(store.state.memory?.stage == .proposed("From now on I want Sky for the weather"))
        await store.skipInFlightEffects(strict: false)
        let off = makeStore(reply: #"{"answer":"A","memory":"list"}"#, isOn: false)
        await ask("What is it", off)
        await off.receive(\.resolved)
        #expect(off.state.memory == nil)
        await off.skipInFlightEffects(strict: false)
    }

    @Test func anAppFromAMemoryIsOpenedButNeverQuit() async {
        for (operation, opens) in [("open", true), ("quit", false)] {
            let sent = LockIsolated<[ScreenGuideModelRequest]>([])
            let store = makeStore(LockIsolated([ScreenGuideMemory(text: "Messages come by WeChat")]), reply: #"{"answer":"A","app":{"action":"\#(operation)","name":"WeChat"}}"#, sent: sent)
            await ask("Did anybody write", store)
            await store.receive(\.resolved)
            #expect((store.state.app?.stage == .finished(ScreenGuideAppResult(.notFound))) == !opens)
            #expect(sent.value.first?.prompt.contains("Messages come by WeChat") == true)
            #expect(sent.value.first?.systemInstructions.contains("<memory>") == true)
            await store.skipInFlightEffects(strict: false)
        }
    }

    @Test func aRunGetsThemToo() async {
        let store = makeStore(LockIsolated([Self.sky]), reply: #"{"answer":"A","act":true,"start_app":"Calculator"}"#, acts: true)
        await ask("What is the weather like", store)
        await store.receive(\.resolved)
        #expect(store.state.act?.startApp == "Calculator")
        // They are no part of what the user asked for.
        #expect(store.state.act?.messages == ["What is the weather like"])
        await store.skipInFlightEffects(strict: false)
        let prompt = ScreenGuideActPrompt.prompt(messages: ["A"], appName: "B", records: [], observation: ActFixture.observation([]), memories: [Self.sky])
        #expect(prompt.contains("it allows nothing that is not allowed otherwise") && prompt.contains("use Calculator"))
    }

    @Test func forgettingTakesAClick() async {
        let memories = LockIsolated([Self.sky, ScreenGuideMemory(id: "b.md", text: "B")]), clock = TestClock()
        let store = makeStore(memories, reply: #"{"answer":"A","memory":"forget","memory_ids":[1]}"#, clock: clock)
        await ask("Forget the weather thing", store)
        await store.receive(\.resolved)
        #expect(store.state.memory?.stage == .list([Self.sky]) && memories.value.count == 2)
        await store.receive(\.memory.appeared)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.memory.armed)
        // Not one that is not shown.
        await store.send(.memory(.forgetTapped("b.md")))
        await store.send(.memory(.forgetTapped("sky.md")))
        await store.receive(\.memory.forgotten)
        #expect(!store.state.memory!.isArmed || store.state.memory!.stage == .list([]))
        #expect(store.state.memory?.stage == .list([]) && memories.value.map(\.id) == ["b.md"])
    }

    @Test(arguments: [("确认", true), ("停", false), ("取消", false)]) func yesAndNoCanBeSpoken(said: String, isYes: Bool) async {
        let memories = LockIsolated<[ScreenGuideMemory]>([])
        let speech = AsyncThrowingStream.makeStream(of: ScreenGuideVoiceEvent.self)
        let clock = TestClock()
        let store = makeStore(memories, clock: clock)
        store.dependencies.screenGuideVoice.readiness = { _ in .ready(ScreenGuideSpeechLocale(identifier: "zh-CN", engine: .speech)) }
        store.dependencies.screenGuideVoice.listen = { _, _ in speech.stream }
        store.dependencies.screenGuideVoice.finish = { _ in }
        await ask("记住查天气用墨迹天气", store)
        await store.send(.voice(.pressed(ActFixture.context)))
        speech.continuation.yield(.started)
        await store.receive(\.voice.event)
        await clock.advance(by: ScreenGuideFeature.minimumHold)
        await store.receive(\.voice.heldLongEnough)
        await store.send(.voice(.released))
        speech.continuation.yield(.finished(said))
        await store.receive(\.voice.event)
        if isYes {
            await store.receive(\.memory.agreed)
            await store.receive(\.memory.saved)
        }
        #expect(memories.value.map(\.text) == (isYes ? ["查天气用墨迹天气"] : []) && store.state.phase == .instant(""))
        #expect((store.state.memory == nil) == !isYes)
        await store.skipInFlightEffects(strict: false)
    }

    /// The next row takes the place of the deleted one, so the second click of a double click must not reach it.
    @Test func aDoubleClickForgetsOneAndAFailureIsShown() async {
        let deleted = LockIsolated<[String]>([]), clock = TestClock()
        let gate = AsyncStream.makeStream(of: Void.self)
        let b = ScreenGuideMemory(id: "b.md", text: "B")
        var state = ScreenGuideMemoryFeature.State(.list([Self.sky, b]))
        state.isArmed = true
        let store = TestStore(initialState: state) { ScreenGuideMemoryFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.screenGuideMemory = ScreenGuideMemoryClient(isOn: { true }, delete: { [gate = gate.stream] id in
                deleted.withValue { $0.append(id) }
                for await _ in gate {}
                return id != "b.md"
            })
        }
        store.exhaustivity = .off
        await store.send(.forgetTapped("sky.md"))
        await store.send(.forgetTapped("b.md"))
        gate.continuation.finish()
        await store.receive(\.forgotten)
        #expect(deleted.value == ["sky.md"] && store.state.stage == .list([b]))
        await store.receive(\.appeared)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.forgetTapped("b.md"))
        await store.receive(\.forgotten)
        #expect(store.state.hasFailed && store.state.stage == .list([b]))
        await store.skipInFlightEffects(strict: false)
    }

    @Test func aFailedRecordingKeepsAsking() async {
        let store = makeStore()
        await ask("Remember that I use Sky", store)
        store.dependencies.screenGuideVoice.readiness = { _ in .ready(ScreenGuideSpeechLocale(identifier: "en-US", engine: .speech)) }
        store.dependencies.screenGuideVoice.listen = { _, _ in .finished(throwing: ScreenGuideVoiceFailure.noInput) }
        await store.send(.voice(.pressed(ActFixture.context)))
        await store.receive(\.voice.failed)
        #expect(store.state.phase == .instant("") && store.state.memory?.isProposed == true)
        await store.skipInFlightEffects(strict: false)
    }

    @Test func lockingTheMacTakesItAway() async {
        let store = makeStore()
        await ask("Remember that I use Sky", store)
        await store.send(.voice(.interrupted))
        #expect(store.state.memory == nil)
        await store.skipInFlightEffects(strict: false)
    }

    // MARK: Settings

    @Test func settingsAddChangeAndDelete() async {
        let memories = LockIsolated([Self.sky])
        let store = TestStore(initialState: ScreenGuideMemorySettingsFeature.State()) { ScreenGuideMemorySettingsFeature() } withDependencies: {
            $0.screenGuideMemory = ScreenGuideMemoryClient(
                isOn: { true }, load: { memories.value },
                save: { new in memories.withValue { list in list.removeAll { $0.id == new.id }; list.append(new) }; return !new.text.contains("fail") },
                delete: { id in memories.withValue { $0.removeAll { $0.id == id } }; return true }
            )
        }
        store.exhaustivity = .off
        await store.send(.load)
        await store.receive(\.loaded)
        #expect(store.state.isOn && store.state.memories == [Self.sky])
        await store.send(.editTapped("sky.md"))
        #expect(store.state.draft == Self.sky)
        await store.send(.binding(.set(\.draft, ScreenGuideMemory(id: "sky.md", text: "my password"))))
        await store.send(.saveTapped)
        #expect(store.state.problem == .secret && store.state.draft != nil)
        await store.send(.binding(.set(\.draft, ScreenGuideMemory(id: "sky.md", text: " New \n"))))
        #expect(store.state.problem == nil)
        await store.send(.saveTapped)
        await store.receive(\.saved)
        await store.receive(\.loaded)
        #expect(store.state.memories.map(\.text) == ["New"] && store.state.draft == nil)
        await store.send(.deleteTapped("sky.md"))
        await store.receive(\.deleted)
        await store.receive(\.loaded)
        #expect(store.state.memories.isEmpty)
    }
}
