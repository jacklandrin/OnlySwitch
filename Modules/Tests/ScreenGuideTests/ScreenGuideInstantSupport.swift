import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// Something that has begun and ends when the test says so, or when it is cancelled.
final class InstantGate: Sendable {
    private let stream = AsyncStream.makeStream(of: Void.self)
    func wait() async { for await _ in stream.stream { break } }
    func open() { stream.continuation.finish() }
}

/// Something many can listen to. A stream that was cancelled cannot be read again, so each listener gets its own.
final class InstantBroadcast<Value: Sendable>: Sendable {
    private struct Listeners: Sendable {
        var latest: Value?
        var next = 0
        var all: [Int: AsyncStream<Value>.Continuation] = [:]
    }
    private let listeners: LockIsolated<Listeners>
    private let isReplaying: Bool

    /// With a value to begin with, a listener gets the current one at once.
    init(_ first: Value? = nil) {
        isReplaying = first != nil
        listeners = LockIsolated(Listeners(latest: first))
    }

    /// How many listen now.
    var count: Int { listeners.value.all.count }

    func stream() -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self)
        let (id, latest) = listeners.withValue { state in
            state.next += 1
            state.all[state.next] = continuation
            return (state.next, state.latest)
        }
        continuation.onTermination = { [listeners] _ in listeners.withValue { $0.all[id] = nil } }
        if let latest { continuation.yield(latest) }
        return stream
    }

    func send(_ value: Value) {
        let all = listeners.withValue { state in
            if isReplaying { state.latest = value }
            return Array(state.all.values)
        }
        for listener in all { listener.yield(value) }
    }
}

/// A made-up Mac that writes down everything that is asked of it.
final class InstantWorld: Sendable {
    /// What can be held up, by the name it has in `calls`.
    enum Part: String, Sendable, CaseIterable { case front, capture, window, switches, act, apps, observe, perform }

    static let model = ScreenGuideDestination(id: "claude", displayName: "Claude")
    static let safari = ScreenGuideContext(pid: 77, appName: "Safari", windowID: 70, displayID: 1, bundleID: "com.apple.Safari")

    let clock = TestClock()
    /// "apps", "open safari", "capture", "ask", "observe", "perform List", "stop" and so on, as they begin.
    let calls = LockIsolated<[String]>([])
    let gates = LockIsolated<[Part: InstantGate]>([:])
    let requests = LockIsolated<[ScreenGuideModelRequest]>([])
    let spoken = LockIsolated<[String]>([])
    let apps = LockIsolated(AppFixture.all)
    let offered = LockIsolated<[ScreenGuideSwitch]>([])
    let known = LockIsolated<[ScreenGuideSwitch]>([])
    let front = LockIsolated<ScreenGuideContext?>(nil)
    let destination = LockIsolated(model)
    let hasConsent = LockIsolated(true)
    /// The model that answers questions. `select` keeps `destination` in step with it.
    let selectedModel = LockIsolated<ScreenGuideModelChoice?>(ModelFixture.haiku)
    /// Where a provider sends now, if not to its usual place.
    let moved = LockIsolated<[String: ScreenGuideDestination]>([:])
    /// What the model's service answers questions with instead of `reply`.
    let failure = LockIsolated<ScreenGuideFailure?>(nil)
    /// The model chosen for operating apps.
    let actModel = LockIsolated<ScreenGuideModelChoice?>(nil)
    /// Destinations without consent, whatever `hasConsent` says. Agreeing removes one.
    let refused = LockIsolated<Set<String>>([])
    let recorded = LockIsolated<[String]>([])
    let reply = LockIsolated(#"{"answer":"From the model"}"#)
    let allowsApps = LockIsolated(true)
    let allowsSwitches = LockIsolated(true)
    let allowsAct = LockIsolated(true)
    let skipsConfirming = LockIsolated(false)
    let hasAccessibility = LockIsolated(true)
    let isAvailable = LockIsolated(true)
    let speaks = LockIsolated(true)
    /// Whether a tap of the talk key keeps listening.
    let opens = LockIsolated(false)
    let isVoiceOverOn = LockIsolated(false)
    /// Whether Skywalk's voice can be heard.
    let speechActivity = InstantBroadcast(false)
    /// Whether one can talk over Skywalk.
    let duplex = InstantBroadcast(false)
    /// The model, a host or a setting may have changed.
    let changes = InstantBroadcast<Void>()
    /// Contexts the run client was given, and the runs it was called with.
    let contexts = LockIsolated<[ScreenGuideContext]>([])
    let runs = LockIsolated<[UUID]>([])
    let steps = LockIsolated<[ScreenGuideStep]>([])
    let observation = LockIsolated<Result<ScreenGuideObservation, ScreenGuideActEnd>>(.success(InstantWorld.page))
    let result = LockIsolated(ScreenGuideStepResult.performed(.scrolled))
    /// Nil never comes to an answer.
    let readiness = LockIsolated<ScreenGuideVoiceReadiness?>(nil)
    let microphone = LockIsolated(ScreenGuideMicrophoneAccess.allowed)
    /// What the latest recording hears, or the first one will.
    var speech: Speech { hearing.value.speech }
    typealias Speech = (stream: AsyncThrowingStream<ScreenGuideVoiceEvent, any Error>, continuation: AsyncThrowingStream<ScreenGuideVoiceEvent, any Error>.Continuation)
    private struct Hearing: Sendable {
        var speech: Speech = AsyncThrowingStream.makeStream(of: ScreenGuideVoiceEvent.self)
        var isTaken = false
    }
    private let hearing = LockIsolated(Hearing())
    /// Prepares the next recording, for words that are there before it begins.
    func hearAgain() { hearing.setValue(Hearing()) }
    /// How many recordings are under way: an open microphone, whatever the state says.
    let recordings = LockIsolated(0)
    /// The microphone of each recording that was begun, and of each that was ended.
    let sources = LockIsolated<[ScreenGuideVoiceSource]>([])
    let finished = LockIsolated<[ScreenGuideVoiceSource]>([])

    /// A list beside a larger text. Neither the largest control nor the largest scroll area can go up by a page.
    static let page = ActFixture.observation([
        ActFixture.button("Everything") { $0.frame = CGRect(x: 0, y: 0, width: 800, height: 600) },
        scrollArea("List", CGRect(x: 0, y: 0, width: 200, height: 600)),
        scrollArea("Text", CGRect(x: 200, y: 0, width: 600, height: 500)),
        scrollArea("Feed", CGRect(x: 0, y: 0, width: 800, height: 550)) { $0.actions = ["AXScrollDownByPage"] },
        scrollArea("Elsewhere", CGRect(x: 2000, y: 0, width: 5000, height: 5000)),
    ])

    static func scrollArea(
        _ name: String, _ frame: CGRect, change: (inout ScreenGuideElementFacts) -> Void = { _ in }
    ) -> ScreenGuideElementFacts {
        ActFixture.button(name) {
            $0.role = "AXScrollArea"
            $0.frame = frame
            $0.actions = ["AXScrollDownByPage", "AXScrollUpByPage"]
            change(&$0)
        }
    }

    func hold(_ part: Part) -> InstantGate {
        let gate = InstantGate()
        gates.withValue { $0[part] = gate }
        return gate
    }
    func has(_ call: String) -> Bool { calls.value.contains(call) }
    func count(_ call: String) -> Int { calls.value.count { $0 == call } }
    func log(_ call: String) { calls.withValue { $0.append(call) } }
    /// Opening, quitting and steps in another app.
    var deeds: [String] { calls.value.filter { ["open ", "quit ", "perform "].contains(where: $0.hasPrefix) } }

    func select(_ choice: ScreenGuideModelChoice) {
        selectedModel.setValue(choice)
        if let destination = destination(of: choice) { self.destination.setValue(destination) }
    }

    /// The host of a provider is another one from now on.
    func move(_ provider: String, to id: String) {
        moved.withValue { $0[provider] = ScreenGuideDestination(id: id, displayName: id) }
        if let choice = selectedModel.value { select(choice) }
    }

    fileprivate func destination(of choice: ScreenGuideModelChoice) -> ScreenGuideDestination? {
        moved.value[choice.provider] ?? ModelFixture.destination(choice)
    }

    /// A stream that was cancelled cannot be read again, so every recording has one of its own.
    fileprivate func record() -> AsyncThrowingStream<ScreenGuideVoiceEvent, any Error> {
        let speech = hearing.withValue { hearing in
            if hearing.isTaken { hearing = Hearing() }
            hearing.isTaken = true
            return hearing.speech
        }
        recordings.withValue { $0 += 1 }
        speech.continuation.onTermination = { [recordings] _ in recordings.withValue { $0 -= 1 } }
        return speech.stream
    }

    fileprivate func pass(_ part: Part, as name: String? = nil) async {
        log(name ?? part.rawValue)
        await gates.value[part]?.wait()
    }
}

/// The panel in the made-up Mac. Waits with a limit, so a wrong implementation fails instead of hanging.
@MainActor
final class InstantPanel {
    typealias Feature = ScreenGuideFeature

    let world: InstantWorld
    let store: TestStoreOf<Feature>
    private var isLost = false
    var state: Feature.State { store.state }
    var result: ScreenGuideAppResult? { if case let .finished(result) = state.app?.stage { result } else { nil } }

    init(
        _ world: InstantWorld = InstantWorld(), context: ScreenGuideContext = ActFixture.context, turns: [ScreenGuideTurn] = [],
        change: (inout Feature.State) -> Void = { _ in }
    ) {
        self.world = world
        var state = Feature.State()
        state.context = context
        state.turns = turns
        change(&state)
        store = TestStore(initialState: state) { Feature() } withDependencies: {
            $0.continuousClock = world.clock
            $0.uuid = .incrementing
            $0.screenGuideModel.destination = { world.destination.value }
            $0.screenGuideModel.stream = { request in
                world.log("ask")
                world.requests.withValue { $0.append(request) }
                // A run that is started waits for its model.
                if request.effort != nil { return answering { _ in try await Task.never() }(request) }
                return answering { _ in
                    if let failure = world.failure.value { throw failure }
                    return world.reply.value
                }(request)
            }
            $0.screenGuideModel.destinationOf = { world.destination(of: $0) }
            $0.screenGuideModel.changes = { world.changes.stream() }
            $0.screenGuidePreferences.hasConsent = { world.hasConsent.value && !world.refused.value.contains($0) }
            $0.screenGuidePreferences.recordConsent = { id in
                world.recorded.withValue { $0.append(id) }
                world.refused.withValue { _ = $0.remove(id) }
            }
            $0.screenGuidePreferences.scope = { .window }
            $0.screenGuidePreferences.speaksReplies = { world.speaks.value }
            $0.screenGuidePreferences.speechLocale = { nil }
            $0.screenGuidePreferences.allowsOpenListening = { world.opens.value }
            $0.screenGuidePreferences.allowsSwitchControl = { world.allowsSwitches.value }
            $0.screenGuidePreferences.allowsAppControl = { world.allowsApps.value }
            $0.screenGuidePreferences.allowsAct = { world.allowsAct.value }
            $0.screenGuidePreferences.actModel = { world.actModel.value }
            $0.screenGuidePreferences.actsWithoutConfirming = { world.skipsConfirming.value }
            $0.screenGuideScreen.hasScreenRecording = { true }
            $0.screenGuideScreen.hasAccessibility = { world.hasAccessibility.value }
            $0.screenGuideScreen.frontContext = { await world.pass(.front); return world.front.value }
            $0.screenGuideScreen.capture = { _, _ in
                await world.pass(.capture)
                return ScreenGuideCapture(jpeg: Data([1]), frame: ActFixture.frame)
            }
            $0.screenGuideScreen.windowFrame = { _ in await world.pass(.window); return ActFixture.frame }
            $0.screenGuideScreen.elements = { _ in [] }
            $0.screenGuideSwitches.offered = { await world.pass(.switches); return world.offered.value }
            $0.screenGuideSwitches.known = { world.known.value }
            $0.screenGuideApps.candidates = { await world.pass(.apps); return world.apps.value }
            $0.screenGuideApps.open = { world.log("open \($0.id)"); return .opened }
            $0.screenGuideApps.quit = { world.log("quit \($0.id)"); return .didQuit }
            $0.screenGuideAct.isAvailable = { context in
                world.contexts.withValue { $0.append(context) }
                await world.pass(.act)
                return world.isAvailable.value
            }
            $0.screenGuideAct.block = { _ in nil }
            $0.screenGuideAct.observe = { run, _, context in
                world.contexts.withValue { $0.append(context) }
                world.runs.withValue { $0.append(run) }
                await world.pass(.observe)
                return try world.observation.value.get()
            }
            $0.screenGuideAct.perform = { run, step in
                world.runs.withValue { $0.append(run) }
                world.steps.withValue { $0.append(step) }
                await world.pass(.perform, as: "perform \(step.facts.name)")
                return world.result.value
            }
            $0.screenGuideAct.picture = { _, _, _ in Data([1]) }
            $0.screenGuideModel.selected = { world.selectedModel.value }
            $0.screenGuideAct.stop = { run in
                world.runs.withValue { $0.append(run) }
                world.log("stop")
            }
            $0.screenGuideSpeaker.isVoiceOverOn = { world.isVoiceOverOn.value }
            $0.screenGuideSpeaker.activity = { world.speechActivity.stream() }
            $0.screenGuideSpeaker.speak = { text in world.spoken.withValue { $0.append(text) } }
            $0.screenGuideSpeaker.read = { _, sentences in for await _ in sentences {} }
            $0.screenGuideVoice.microphone = { world.microphone.value }
            $0.screenGuideVoice.readiness = { _ in
                if let readiness = world.readiness.value { return readiness }
                try? await Task.never()
                return .unsupported
            }
            $0.screenGuideVoice.listen = { _, source in
                world.log("listen")
                world.sources.withValue { $0.append(source) }
                return world.record()
            }
            $0.screenGuideVoice.duplex = { world.duplex.stream() }
            $0.screenGuideVoice.pauseOpen = { world.log("pause") }
            $0.screenGuideVoice.finish = { source in
                world.log("finish")
                world.finished.withValue { $0.append(source) }
            }
        }
        store.exhaustivity = .off
    }

    func submit(_ question: String) async {
        await store.send(.binding(.set(\.question, question)))
        await store.send(.submitTapped)
    }

    func until(_ what: String, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async {
        // Once it is off course, nothing later can be reached either.
        guard !isLost else { return }
        let deadline = ContinuousClock.now + .seconds(3)
        repeat {
            await store.skipReceivedActions(strict: false)
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(2))
        } while ContinuousClock.now < deadline
        isLost = true
        Issue.record("Not reached: \(what). Calls: \(world.calls.value), phase: \(state.phase)", sourceLocation: sourceLocation)
    }

    /// Lets everything happen that can happen without more time or an open gate.
    func settle() async {
        for _ in 0..<10 {
            await store.skipReceivedActions(strict: false)
            try? await Task.sleep(for: .milliseconds(2))
        }
    }

    /// Until the app part tells how it ended.
    func finished(sourceLocation: SourceLocation = #_sourceLocation) async {
        await until("the result", sourceLocation: sourceLocation) { result != nil }
        await settle()
    }

    /// Until the offer can be answered.
    func armed(sourceLocation: SourceLocation = #_sourceLocation) async {
        await until("the offer", sourceLocation: sourceLocation) { state.app?.isWaiting == true }
        await settle()
        await world.clock.advance(by: Feature.armDelay)
        await until("an armed offer", sourceLocation: sourceLocation) { state.app?.isArmed == true }
    }

    /// The question went to the model exactly as it was asked, and nothing was done instead.
    func expectAsked(_ question: String, sourceLocation: SourceLocation = #_sourceLocation) async {
        await until("the model's answer", sourceLocation: sourceLocation) { state.phase == .answered("From the model") }
        #expect(world.requests.value.count == 1, sourceLocation: sourceLocation)
        #expect(world.requests.value.first?.prompt.contains("Question: \(question)") == true, sourceLocation: sourceLocation)
        #expect(state.turns.map(\.question) == [question], sourceLocation: sourceLocation)
        #expect(state.app == nil && world.deeds.isEmpty, sourceLocation: sourceLocation)
        await close()
    }

    /// Nothing left the Mac, and the conversation does not know of it.
    func expectNoModel(sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(world.requests.value.isEmpty && !world.has("capture"), sourceLocation: sourceLocation)
        #expect(state.turns.isEmpty, sourceLocation: sourceLocation)
    }

    /// Ends everything, so that no effect outlives the test.
    func close() async {
        for gate in world.gates.value.values { gate.open() }
        await store.skipInFlightEffects(strict: false)
    }
}
