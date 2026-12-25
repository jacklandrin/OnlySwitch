import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// A model that the test plays, piece by piece. Requests are counted from 1.
final class ActModel: Sendable {
    private typealias Reply = AsyncThrowingStream<ScreenGuideModelEvent, any Error>

    let requests = LockIsolated<[ScreenGuideModelRequest]>([])
    /// Requests that were given up before they had ended.
    let cancelled = LockIsolated<Set<Int>>([])
    private let replies = LockIsolated<[Reply.Continuation]>([])

    func stream(_ request: ScreenGuideModelRequest) -> AsyncThrowingStream<ScreenGuideModelEvent, any Error> {
        let (stream, continuation) = Reply.makeStream(of: ScreenGuideModelEvent.self)
        let number = replies.withValue { $0.append(continuation); return $0.count }
        continuation.onTermination = { [cancelled] reason in
            if case .cancelled = reason { cancelled.withValue { _ = $0.insert(number) } }
        }
        // Last, because this is what tests wait for.
        requests.withValue { $0.append(request) }
        return stream
    }

    func send(_ event: ScreenGuideModelEvent, to request: Int = 1) { reply(request)?.yield(event) }
    func write(_ text: String, to request: Int = 1) { send(.text(text), to: request) }
    func write(lines: String..., to request: Int = 1) { write(lines.map { $0 + "\n" }.joined(), to: request) }
    func finish(_ request: Int = 1) { reply(request)?.finish() }
    func fail(_ failure: ScreenGuideFailure, _ request: Int = 1) { reply(request)?.finish(throwing: failure) }

    private func reply(_ request: Int) -> Reply.Continuation? {
        let all = replies.value
        guard all.indices.contains(request - 1) else { Issue.record("Request \(request) was never made"); return nil }
        return all[request - 1]
    }
}

/// An app with enough named controls to need no picture. Every look finds a change, unless the test says otherwise.
final class ActWorld: Sendable {
    // Element ids. One per line: with several in one `let`, the compiler gave them all the first value.
    static let one = 1
    static let two = 2
    static let three = 3
    static let title = 8
    static let delete = 9
    static let buy = 10
    static let ok = 13
    static let link = 14
    /// Gone for good, so it is left to the user.
    static let empty = 16
    static let done = ActFixture.step(#""type":"done","reason":"Ready""#)
    static let need = #"{"need":"screenshot"}"#
    static let scroll = ActFixture.step(#""type":"scroll","element":11,"direction":"down""#)
    static let choose = ActFixture.step(#""type":"choose_menu","element":12"#)
    static let type = ActFixture.step(#""type":"set_text","element":8,"mode":"replace","text":"Hi""#)

    let clock = TestClock()
    let model = ActModel()
    /// "observe 1", "ask", "picture", "perform 1.0 One", "stop", in order.
    let calls = LockIsolated<[String]>([])
    /// The last one repeats.
    let results = LockIsolated<[ScreenGuideStepResult]>([.performed(.changed)])
    let observation = LockIsolated<@Sendable (_ generation: Int) -> ScreenGuideObservation>({ ActWorld.look($0) })
    let onPicture = LockIsolated<@Sendable () throws -> Void>({})
    /// While there is one, a step waits for it before it returns.
    let gate = LockIsolated<AsyncStream<Void>?>(nil)
    let allowsAct = LockIsolated(true)
    let skipsConfirming = LockIsolated(true)
    let isVoiceOverOn = LockIsolated(false)
    let hasConsent = LockIsolated(true)
    /// The model chosen for operating apps.
    let actModel = LockIsolated<ScreenGuideModelChoice?>(nil)
    /// Destinations without consent, whatever `hasConsent` says.
    let refused = LockIsolated<Set<String>>([])
    /// Destinations whose consent was looked up, in order.
    let checked = LockIsolated<[String]>([])
    let onConsent = LockIsolated<@Sendable () -> Void>({})
    let hasDestination = LockIsolated(true)
    let windowFrame = LockIsolated<CGRect?>(ActFixture.frame)
    // For runs through several apps and with the pointer; see ScreenGuideActAppSupport.
    /// Instead of `observation`, where it matters which app is looked at.
    let onObserve = LockIsolated<(@Sendable (ScreenGuideContext, Int) throws -> ScreenGuideObservation)?>(nil)
    /// Every app that was looked at.
    let contexts = LockIsolated<[ScreenGuideContext]>([])
    /// The window of the latest look, the only one that has a frame and can be captured.
    let window = LockIsolated<UInt32>(0)
    let allowsApps = LockIsolated(true)
    let apps = LockIsolated<[ScreenGuideApp]>([])
    let front = LockIsolated<ScreenGuideContext?>(ActFixture.context)
    /// What opening or quitting an app does and returns.
    let onApp = LockIsolated<@Sendable (ScreenGuideApp) -> ScreenGuideAppOutcome>({ _ in .openFailed })
    /// While there is one, opening and quitting wait for it.
    let appGate = LockIsolated<AsyncStream<Void>?>(nil)
    /// What lies under the pointer. Nothing, unless the test says otherwise.
    let onPoint = LockIsolated<@Sendable (ScreenGuideStep) throws -> [ScreenGuideElementFacts?]>({ step in
        step.operation.pointerStarts.map { _ in nil }
    })

    var performed: [String] { calls.value.filter { $0.hasPrefix("perform ") }.map { String($0.dropFirst(8)) } }
    /// What keeps the run from beginning, whatever is in front.
    let block = LockIsolated<ScreenGuideActBlock?>(nil)
    var looks: Int { calls.value.count { $0.hasPrefix("observe ") } }
    func log(_ call: String) { calls.withValue { $0.append(call) } }

    func app(_ call: String, _ app: ScreenGuideApp) async -> ScreenGuideAppOutcome {
        log("\(call) \(app.bundleID)")
        if let gate = appGate.value { for await _ in gate { break } }
        return onApp.value(app)
    }

    static func press(_ element: Int) -> String { ActFixture.step(#""type":"press","element":\#(element),"reason":"R\#(element)""#) }

    static func look(_ generation: Int, bundleID: String? = "com.apple.Notes") -> ScreenGuideObservation {
        ActFixture.observation(
            ["One", "Two", "Three", "Four", "Five", "Six", "Seven"].map { ActFixture.button($0) } + [
                ActFixture.field("Title"), ActFixture.button("Delete"), ActFixture.button("Buy now"),
                ActFixture.button("List") { $0.role = "AXScrollArea"; $0.actions = ["AXScrollDownByPage", "AXScrollUpByPage"] },
                ActFixture.menuItem("Export…"), ActFixture.button("OK") { $0.isDefaultButton = true },
                ActFixture.button("Docs") { $0.link = URL(string: "https://example.com") },
                ActFixture.button("Look \(generation)") { $0.role = "AXStaticText"; $0.actions = [] },
                ActFixture.button("Empty Trash"),
            ] + ActFixture.digits, bundleID: bundleID
        )
    }

    func perform(_ step: ScreenGuideStep) async -> ScreenGuideStepResult {
        log("perform \(step.generation).\(step.index) \(step.facts.name)")
        if let gate = gate.value { for await _ in gate { break } }
        return results.withValue { $0.count > 1 ? $0.removeFirst() : $0[0] }
    }
}

/// One run in the made-up app. Waits with a limit, so a wrong implementation fails instead of hanging.
@MainActor
final class ActRun {
    typealias Feature = ScreenGuideActFeature
    typealias ID = ScreenGuideStep.ID

    let world: ActWorld
    let store: TestStoreOf<Feature>
    private(set) var isLost = false
    var model: ActModel { world.model }
    var stage: Feature.Stage { store.state.stage }
    var end: ScreenGuideActEnd? { if case let .finished(end) = stage { end } else { nil } }

    init(_ world: ActWorld = ActWorld(), goal: String = "Make a note", isUnattended: Bool = true, change: (inout Feature.State) -> Void = { _ in }) {
        self.world = world
        var state = Feature.State(context: ActFixture.context, goal: goal, isUnattended: isUnattended)
        state.isArmed = true
        change(&state)
        store = TestStore(initialState: state) { Feature() } withDependencies: {
            $0.continuousClock = world.clock
            $0.uuid = .incrementing
            $0.screenGuideAct.block = { context in
                if let block = world.block.value { return block }
                if ScreenGuideActPolicy.isDenied(bundleID: context.bundleID, own: nil) { return .deniedApp }
                return world.front.value?.pid == context.pid ? nil : .leftApp
            }
            $0.screenGuideAct.observe = { _, generation, context in
                world.log("observe \(generation)")
                world.contexts.withValue { $0.append(context) }
                let seen = try world.onObserve.value?(context, generation) ?? world.observation.value(generation)
                world.window.setValue(seen.windowID)
                return seen
            }
            $0.screenGuideAct.pointerFacts = { _, step in
                world.log("point \(step.generation).\(step.index)")
                return try world.onPoint.value(step)
            }
            $0.screenGuideApps.candidates = { world.apps.value }
            $0.screenGuideApps.open = { await world.app("open", $0) }
            $0.screenGuideApps.quit = { await world.app("quit", $0) }
            $0.screenGuideScreen.frontContext = { world.front.value }
            $0.screenGuideAct.picture = { run, _, windowID in
                #expect(run == UUID(0) && windowID == world.window.value && windowID != 0)
                world.log("picture")
                try world.onPicture.value()
                return Data([1])
            }
            $0.screenGuideAct.perform = { _, step in await world.perform(step) }
            $0.screenGuideAct.stop = { _ in world.log("stop") }
            $0.screenGuideModel.selected = { world.hasDestination.value ? ModelFixture.haiku : nil }
            $0.screenGuideModel.destination = {
                world.hasDestination.value ? ScreenGuideDestination(id: "claude", displayName: "Claude") : nil
            }
            $0.screenGuideModel.stream = { request in
                world.log("ask")
                return world.model.stream(request)
            }
            $0.screenGuideModel.destinationOf = ModelFixture.destination
            $0.screenGuidePreferences.hasConsent = { id in
                world.checked.withValue { $0.append(id) }
                let hasConsent = world.hasConsent.value && !world.refused.value.contains(id)
                world.onConsent.value()
                return hasConsent
            }
            $0.screenGuidePreferences.allowsAct = { world.allowsAct.value }
            $0.screenGuidePreferences.allowsAppControl = { world.allowsApps.value }
            $0.screenGuidePreferences.actModel = { world.actModel.value }
            $0.screenGuidePreferences.actsWithoutConfirming = { world.skipsConfirming.value }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuideSpeaker.isVoiceOverOn = { world.isVoiceOverOn.value }
            $0.screenGuideScreen.windowFrame = { $0 == world.window.value && $0 != 0 ? world.windowFrame.value : nil }
        }
        store.exhaustivity = .off
    }

    /// The step that is shown or under way.
    var shown: ID? {
        switch stage {
        case let .confirming(step, _), let .previewing(step), let .handingOver(step, _), let .performing(step): step.id
        default: nil
        }
    }
    var isPreviewing: Bool { if case .previewing = stage { true } else { false } }
    /// How long a step that is shown now stays before it runs.
    var previewTime: Duration { store.state.hasShownStep ? Feature.followingPreviewTime : Feature.previewTime }
    var isPerforming: Bool { if case .performing = stage { true } else { false } }
    var isHandingOver: Bool { if case .handingOver = stage { true } else { false } }
    var warnings: [ScreenGuideActWarning]? { if case let .confirming(_, warnings) = stage { warnings } else { nil } }

    /// Starts and waits for the first request.
    func start(sourceLocation: SourceLocation = #_sourceLocation) async {
        await store.send(.startTapped)
        await asked(1, sourceLocation: sourceLocation)
    }

    func until(_ what: String, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async {
        // Once a run is off course, nothing later can be reached either.
        guard !isLost else { return }
        let deadline = ContinuousClock.now + .seconds(3)
        repeat {
            await store.skipReceivedActions(strict: false)
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(2))
        } while ContinuousClock.now < deadline
        isLost = true
        Issue.record("Not reached: \(what). Calls: \(world.calls.value), stage: \(stage)", sourceLocation: sourceLocation)
    }

    /// Lets everything happen that can happen without more time or text.
    func settle() async {
        for _ in 0..<5 { await store.skipReceivedActions(strict: false) }
    }

    func advance(_ duration: Duration) async {
        await settle()
        await world.clock.advance(by: duration)
        await settle()
    }

    func asked(_ count: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        await until("request \(count)", sourceLocation: sourceLocation) { model.requests.value.count >= count }
    }

    func ended(_ end: ScreenGuideActEnd, sourceLocation: SourceLocation = #_sourceLocation) async {
        await until("the end", sourceLocation: sourceLocation) { self.end != nil }
        #expect(self.end == end, sourceLocation: sourceLocation)
    }

    /// Waits for a step that runs by itself, and lets it.
    func pass(_ generation: Int, _ index: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        let id = ID(generation, index)
        await until("preview of \(id)", sourceLocation: sourceLocation) { isPreviewing && shown == id }
        await advance(previewTime)
        await until("step \(id)", sourceLocation: sourceLocation) { hasPerformed(generation, index) }
        await settle()
    }

    /// Waits for a step that asks, and until its button can be used.
    func armed(_ generation: Int, _ index: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        await until("step \(generation).\(index)", sourceLocation: sourceLocation) { shown == ID(generation, index) }
        for _ in 0..<10 where !store.state.isArmed { await advance(ScreenGuideFeature.armDelay) }
        #expect(store.state.isArmed, sourceLocation: sourceLocation)
    }

    func confirm(_ generation: Int, _ index: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        await armed(generation, index, sourceLocation: sourceLocation)
        await store.send(.confirmTapped(ID(generation, index)))
        await until("step \(generation).\(index)", sourceLocation: sourceLocation) { hasPerformed(generation, index) }
        await settle()
    }

    private func hasPerformed(_ generation: Int, _ index: Int) -> Bool {
        world.performed.contains { $0.hasPrefix("\(generation).\(index) ") }
    }

    /// Whatever arrives and however long it takes, no step runs, nobody is asked and the end stays.
    func expectNothingMore(_ end: ScreenGuideActEnd, sourceLocation: SourceLocation = #_sourceLocation) async {
        let before = world.calls.value
        let count = model.requests.value.count
        #expect(self.end == end, sourceLocation: sourceLocation)
        for request in 1...max(count, 1) where count > 0 { model.write(lines: ActWorld.press(5), ActWorld.press(6), to: request) }
        for _ in 0..<5 { await advance(.seconds(100)) }
        #expect(world.calls.value == before, sourceLocation: sourceLocation)
        #expect(self.end == end, sourceLocation: sourceLocation)
    }

    /// Ends the run, so that no effect outlives the test.
    func close() async {
        await store.send(.stopTapped)
        await store.skipInFlightEffects(strict: false)
    }
}
