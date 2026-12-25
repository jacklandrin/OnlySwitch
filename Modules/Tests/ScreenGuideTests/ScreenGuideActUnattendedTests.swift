import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// Which steps may run without a confirmation.
struct ScreenGuideActUnattendedPolicyTests {
    private func runs(
        _ operation: ScreenGuideOperation, _ facts: ScreenGuideElementFacts, _ warnings: [ScreenGuideActWarning] = [],
        in bundleID: String? = "com.apple.Notes"
    ) -> Bool {
        ScreenGuideActPolicy.runsUnattended(
            ScreenGuideStep(generation: 1, elementID: 1, operation: operation, facts: facts), warnings: warnings, bundleID: bundleID
        )
    }

    @Test func ordinaryStepsRun() {
        #expect(runs(.press, ActFixture.button("New")))
        #expect(runs(.choose, ActFixture.menuItem("Export…")))
        #expect(runs(.focus, ActFixture.field("Title")))
        #expect(runs(.replaceText("Hi"), ActFixture.field("Title")))
        #expect(runs(.insertText("Hi"), ActFixture.field("Title")))
    }

    @Test(arguments: ScreenGuideActWarning.allCases.filter { $0 != .unnamedPoint })
    func anyWarningAsks(warning: ScreenGuideActWarning) { #expect(!runs(.press, ActFixture.button("New"), [warning])) }

    @Test(arguments: ["com.apple.Safari", "com.google.Chrome.app.abc", "com.operasoftware.OperaGX", "org.mozilla.firefox", "", nil])
    func browsersAndUnknownAppsAsk(bundleID: String?) {
        #expect(!runs(.press, ActFixture.button("New"), in: bundleID))
        #expect(!runs(.replaceText("Hi"), ActFixture.field("Title"), in: bundleID))
    }

    @Test func linksAskAlsoWithoutAnAddress() {
        #expect(!runs(.press, ActFixture.button("More") { $0.link = URL(string: "https://example.com") }))
        #expect(!runs(.press, ActFixture.button("More") { $0.role = "AXLink" }))
        #expect(!runs(.press, ActFixture.button("More") { $0.subrole = "AXTextLink" }))
    }
}

@MainActor
struct ScreenGuideActUnattendedTests {
    private typealias Feature = ScreenGuideActFeature
    private typealias ID = ScreenGuideStep.ID
    private nonisolated static let press = ActFixture.step(#""type":"press","element":1,"reason":"R""#)
    private nonisolated static let done = ActFixture.step(#""type":"done","reason":"Ready""#)

    private final class World: Sendable {
        let looks: LockIsolated<[[ScreenGuideElementFacts]]>
        let replies: LockIsolated<[String]>
        let bundleID = LockIsolated<String?>("com.apple.Notes")
        let performed = LockIsolated<[ScreenGuideOperation]>([])
        let result = LockIsolated(ScreenGuideStepResult.performed(.changed))
        // One per line: with several in one `let`, the compiler gave them all the first value.
        let allowsAct = LockIsolated(true)
        let skipsConfirming = LockIsolated(true)
        let isVoiceOverOn = LockIsolated(false)
        let windowFrame = LockIsolated<CGRect?>(ActFixture.frame)

        init(_ looks: [[ScreenGuideElementFacts]], _ replies: [String]) {
            self.looks = LockIsolated(looks); self.replies = LockIsolated(replies)
        }
        /// The last item repeats.
        static func next<Item: Sendable>(_ items: LockIsolated<[Item]>) -> Item {
            items.withValue { $0.count > 1 ? $0.removeFirst() : $0[0] }
        }
    }

    /// Started, with the first step decided.
    private func start(
        _ world: World, _ clock: TestClock<Duration>, isUnattended: Bool = true, change: (inout Feature.State) -> Void = { _ in }
    ) async -> TestStoreOf<Feature> {
        var state = Feature.State(context: ActFixture.context, goal: "Make a note", isUnattended: isUnattended)
        state.isArmed = true
        change(&state)
        let store = TestStore(initialState: state) { Feature() } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .incrementing
            $0.screenGuideAct.observe = { _, _, _ in ActFixture.observation(World.next(world.looks), bundleID: world.bundleID.value) }
            $0.screenGuideAct.perform = { _, step in
                world.performed.withValue { $0.append(step.operation) }
                return world.result.value
            }
            $0.screenGuideAct.stop = { _ in }
            $0.screenGuideModel.selected = { ModelFixture.haiku }
            $0.screenGuideModel.destinationOf = ModelFixture.destination
            $0.screenGuideModel.destination = { ScreenGuideDestination(id: "claude", displayName: "Claude") }
            $0.screenGuideAct.picture = { _, _, _ in Data([1]) }
            $0.screenGuideModel.stream = answering { _ in World.next(world.replies) }
            $0.screenGuidePreferences.hasConsent = { _ in true }
            $0.screenGuidePreferences.allowsAct = { world.allowsAct.value }
            $0.screenGuidePreferences.allowsAppControl = { false }
            $0.screenGuidePreferences.actModel = { nil }
            $0.screenGuidePreferences.actsWithoutConfirming = { world.skipsConfirming.value }
            $0.screenGuidePreferences.speaksReplies = { false }
            $0.screenGuideSpeaker.isVoiceOverOn = { world.isVoiceOverOn.value }
            $0.screenGuideScreen.windowFrame = { _ in world.windowFrame.value }
        }
        store.exhaustivity = .off
        await store.send(.startTapped)
        await store.receive(\.proposed)
        return store
    }

    private func isPreviewing(_ store: TestStoreOf<Feature>) -> Bool {
        if case .previewing = store.state.stage { true } else { false }
    }

    private func warnings(_ store: TestStoreOf<Feature>) -> [ScreenGuideActWarning]? {
        if case let .confirming(_, warnings) = store.state.stage { warnings } else { nil }
    }

    @Test(arguments: [
        (press, ActFixture.button("New"), .press), (press, ActFixture.field("Title"), .focus),
        (ActFixture.step(#""type":"choose_menu","element":1"#), ActFixture.menuItem("Export…"), .choose),
        (ActFixture.step(#""type":"set_text","element":1,"text":"Hi","mode":"replace""#), ActFixture.field("Title"), .replaceText("Hi")),
    ] as [(String, ScreenGuideElementFacts, ScreenGuideOperation)])
    func anOrdinaryStepRunsAfterItWasShown(reply: String, facts: ScreenGuideElementFacts, operation: ScreenGuideOperation) async {
        let clock = TestClock()
        let world = World([[facts], [facts, ActFixture.button("Other")]], [reply, Self.done])
        let store = await start(world, clock)
        #expect(isPreviewing(store) && store.state.highlight == facts.frame && store.state.isRunning && !store.state.isArmed)
        #expect(ScreenGuideActReport.announcement(for: store.state)?.contains(ScreenGuideActReport.target(of: ScreenGuideStep(
            generation: 1, elementID: 1, operation: operation, facts: facts
        ))) == true)
        await clock.advance(by: Feature.previewTime - .milliseconds(1))
        #expect(isPreviewing(store) && world.performed.value.isEmpty)
        // It is not a confirmation, so there is nothing to confirm.
        await store.send(.confirmTapped(ID(1)))
        #expect(world.performed.value.isEmpty)
        await clock.advance(by: .milliseconds(1))
        await store.receive(\.previewEnded)
        await store.receive(\.performed)
        await store.receive(\.proposed)
        #expect(world.performed.value == [operation] && store.state.stage == .finished(.done("Ready")))
    }

    @Test(arguments: ["setting", "offer", "browser", "unknown app", "link", "VoiceOver"])
    func otherwiseTheStepIsConfirmedAsUsual(reason: String) async {
        let clock = TestClock()
        let button = ActFixture.button("New") { if reason == "link" { $0.link = URL(string: "https://example.com") } }
        let world = World([[button], []], [Self.press, Self.done])
        if reason == "setting" { world.skipsConfirming.setValue(false) }
        if reason == "browser" { world.bundleID.setValue("com.apple.Safari") }
        if reason == "unknown app" { world.bundleID.setValue(nil) }
        if reason == "VoiceOver" { world.isVoiceOverOn.setValue(true) }
        let store = await start(world, clock, isUnattended: reason != "offer")
        #expect(warnings(store) == [])
        await clock.advance(by: .seconds(10))
        await store.receive(\.armed)
        #expect(warnings(store) == [] && world.performed.value.isEmpty)
        await store.send(.confirmTapped(ID(1)))
        await store.receive(\.performed)
        #expect(world.performed.value == [.press])
        await store.skipInFlightEffects(strict: false)
    }

    @Test func stepsWithAWarningAreConfirmed() async {
        let clock = TestClock()
        for (facts, warning) in [
            (ActFixture.button("OK") { $0.isDefaultButton = true }, ScreenGuideActWarning.defaultButton), (ActFixture.field(""), .unnamedField),
        ] {
            let store = await start(World([[facts]], [Self.press]), clock)
            #expect(warnings(store) == [warning])
            await store.send(.stopTapped)
        }
    }

    @Test func aStepThatMayRepeatIsConfirmed() async {
        let clock = TestClock()
        let new = ActFixture.button("New")
        let field = ActFixture.field("Title")
        // The field's step is uncertain; then something else changes, and the field is proposed again.
        let store = await start(World([[field, new]], [Self.press]), clock) { state in
            state.records = [ScreenGuideActRecord(
                step: ScreenGuideStep(generation: 0, elementID: 1, operation: .focus, facts: field), outcome: .unconfirmed
            )]
        }
        #expect(warnings(store) == [.mayRepeat])
        await store.send(.stopTapped)
    }

    @Test func handOversAndBlocksStayAsTheyAre() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("Delete Permanently")]], [Self.press])
        let store = await start(world, clock)
        guard case .handingOver(_, .deletes) = store.state.stage else { Issue.record("Not handed over"); return }
        await clock.advance(by: .seconds(10))
        #expect(world.performed.value.isEmpty)
        await store.send(.stopTapped)
        let blocked = await start(World([[ActFixture.button("Buy")]], [Self.press]), clock)
        #expect(blocked.state.stage == .finished(.blocked(.payment)))
    }

    @Test(arguments: [ScreenGuideActEnd.stopped, .blocked(.leftApp)])
    func stoppingDuringThePreviewDoesNothing(end: ScreenGuideActEnd) async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = await start(world, clock)
        await clock.advance(by: .seconds(1))
        #expect(isPreviewing(store))
        await store.send(end == .stopped ? .stopTapped : .interrupted(end))
        #expect(store.state.stage == .finished(end))
        await clock.advance(by: .seconds(10))
        await store.send(.previewEnded(ID(1)))
        await store.finish()
        #expect(world.performed.value.isEmpty && store.state.stage == .finished(end))
    }

    @Test func aWindowThatMovesDuringThePreviewMakesTheStepOutOfDate() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = await start(world, clock)
        await clock.advance(by: .seconds(1))
        world.windowFrame.setValue(ActFixture.frame.offsetBy(dx: 50, dy: 0))
        await clock.advance(by: .milliseconds(500))
        await store.receive(\.targetMoved)
        await store.receive(\.proposed)
        #expect(isPreviewing(store) && store.state.generation == 2)
        // Belongs to the step before.
        await store.send(.previewEnded(ID(1)))
        #expect(isPreviewing(store) && world.performed.value.isEmpty)
        await store.send(.stopTapped)
    }

    @Test(arguments: [false, true])
    func turningItOffDuringThePreviewAsksForTheSameStep(byVoiceOver: Bool) async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = await start(world, clock)
        if byVoiceOver { world.isVoiceOverOn.setValue(true) } else { world.skipsConfirming.setValue(false) }
        await clock.advance(by: Feature.previewTime)
        await store.receive(\.previewEnded)
        #expect(warnings(store) == [] && store.state.generation == 1 && !store.state.isArmed)
        await store.send(.confirmTapped(ID(1)))
        #expect(world.performed.value.isEmpty)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.confirmTapped(ID(1)))
        await store.receive(\.performed)
        #expect(world.performed.value == [.press])
        await store.skipInFlightEffects(strict: false)
    }

    @Test func turningActOffDuringThePreviewEndsTheRun() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        let store = await start(world, clock)
        world.allowsAct.setValue(false)
        await clock.advance(by: Feature.previewTime)
        await store.receive(\.previewEnded)
        #expect(store.state.stage == .finished(.notAllowed) && world.performed.value.isEmpty)
    }

    @Test func theStepLimitStillEndsARun() async {
        let clock = TestClock()
        // Every look differs, so nothing but the limit ends the run.
        let looks = (0...Feature.maximumSteps).map { [ActFixture.button("New"), ActFixture.button("Item \($0)")] }
        let world = World(looks, [Self.press])
        let store = await start(world, clock)
        for step in 1...Feature.maximumSteps {
            #expect(isPreviewing(store))
            await clock.advance(by: step == 1 ? Feature.previewTime : Feature.followingPreviewTime)
            await store.receive(\.performed)
            if step < Feature.maximumSteps { await store.receive(\.proposed) }
        }
        #expect(store.state.stage == .finished(.stepLimit) && world.performed.value.count == Feature.maximumSteps)
    }

    @Test func theSameStepWithoutAnyEffectStillEndsTheRun() async {
        let clock = TestClock()
        let world = World([[ActFixture.button("New")]], [Self.press])
        world.result.setValue(.performed(.unconfirmed))
        let store = await start(world, clock)
        await clock.advance(by: Feature.previewTime)
        await store.receive(\.performed)
        await store.receive(\.proposed)
        #expect(store.state.stage == .finished(.noProgress) && world.performed.value.count == 1)
    }
}
