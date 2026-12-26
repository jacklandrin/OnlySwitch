import ComposableArchitecture
import Foundation
import Testing
@testable import ScreenGuide

/// The draft on the panel, by itself. Only a click on its button creates anything.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideDelegateFeatureTests {
    typealias Feature = ScreenGuideDelegateFeature

    nonisolated static let targets = ScreenGuideDelegateTargets(
        projects: [.init(id: "p1", name: "OnlySwitch"), .init(id: "p2", name: "Website")],
        agents: [.init(id: "claude", name: "Claude", isDefault: false), .init(id: "codex", name: "Codex", isDefault: true)]
    )

    private func makeStore(
        messages: [String] = ["Give it to Orca for OnlySwitch"], clock: TestClock<Duration>, orders: LockIsolated<[ScreenGuideDelegateOrder]>,
        isOn: LockIsolated<Bool> = LockIsolated(true), opened: LockIsolated<Int> = LockIsolated(0),
        targets: @escaping @Sendable () async -> Result<ScreenGuideDelegateTargets, ScreenGuideDelegateFailure> = { .success(Self.targets) },
        result: @escaping @Sendable () async -> ScreenGuideDelegateFailure? = { nil }
    ) -> TestStoreOf<Feature> {
        let draft = ScreenGuideDelegateDraft(title: "Fix keys", task: "They do not stay.", project: nil)!
        let store = TestStore(initialState: Feature.State(draft, messages: messages)) { Feature() } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .constant(UUID(uuidString: "00000000-0000-0000-0000-00000000ABCD")!)
            $0.screenGuideDelegate = ScreenGuideDelegateClient(
                isOn: { isOn.value }, targets: targets,
                create: { order in orders.withValue { $0.append(order) }; return await result() }, openOrca: { opened.withValue { $0 += 1 } }
            )
        }
        store.exhaustivity = .off
        return store
    }

    /// Shown, loaded and long enough on screen.
    private func show(_ store: TestStoreOf<Feature>, _ clock: TestClock<Duration>) async {
        await store.send(.appeared)
        await store.receive(\.targetsLoaded)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
    }

    @Test func whatIsShownIsWhatIsCreatedOnce() async {
        let clock = TestClock(), orders = LockIsolated<[ScreenGuideDelegateOrder]>([])
        // Orca answers only after the second click and the late change.
        let (answers, answer) = AsyncStream<Void>.makeStream()
        let store = makeStore(clock: clock, orders: orders, result: {
            for await _ in answers { break }
            return nil
        })
        await store.send(.appeared)
        await store.receive(\.targetsLoaded)
        #expect(store.state.projectID == "p1" && store.state.agentID == "codex")
        // An earlier click.
        await store.send(.createTapped)
        #expect(orders.value.isEmpty)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        await store.send(.textChanged("Mine\u{202E}\nand more"))
        await store.send(.agentSelected("claude"))
        let shown = store.state.text
        await store.send(.createTapped)
        #expect(store.state.stage == .creating)
        await store.send(.createTapped)
        await store.send(.textChanged("Something else"))
        answer.yield()
        await store.receive(\.finished)
        #expect(store.state.stage == .created && shown == "Mine\nand more" && store.state.text == shown)
        #expect(orders.value == [.init(name: "fix-keys-abcd", text: shown, projectID: "p1", agentID: "claude")])
        await store.send(.createTapped)
        #expect(orders.value.count == 1)
    }

    @Test func aProjectATextAndTheSettingAreNeeded() async {
        let clock = TestClock(), orders = LockIsolated<[ScreenGuideDelegateOrder]>([]), isOn = LockIsolated(true)
        let store = makeStore(messages: ["Give it to Orca"], clock: clock, orders: orders, isOn: isOn)
        await show(store, clock)
        #expect(store.state.projectID == nil && !store.state.canCreate)
        await store.send(.createTapped)
        await store.send(.projectSelected("unknown"))
        #expect(store.state.projectID == nil)
        await store.send(.projectSelected("p2"))
        #expect(store.state.canCreate)
        await store.send(.textChanged(" \n"))
        await store.send(.createTapped)
        await store.send(.textChanged(String(repeating: "a", count: 8001)))
        #expect(store.state.isTooLong)
        await store.send(.createTapped)
        await store.send(.textChanged("Fix it"))
        isOn.setValue(false)
        await store.send(.createTapped)
        await store.receive(\.declineTapped)
        #expect(orders.value.isEmpty && store.state.stage == .editing)
    }

    /// Locked while Orca was asked.
    @Test func whoeverUnlocksTheMacCannotCreate() async {
        let clock = TestClock(), orders = LockIsolated<[ScreenGuideDelegateOrder]>([])
        let store = makeStore(clock: clock, orders: orders, result: { .refused })
        await show(store, clock)
        var state = store.state
        state.stage = .creating
        state.forget()
        let locked = TestStore(initialState: state) { Feature() }
        await locked.send(.finished(.refused)) { $0.stage = .dropped; $0.problem = .refused }
        await locked.send(.appeared)
        await locked.send(.textChanged("x"))
        await locked.send(.createTapped)
        #expect(locked.state.text.isEmpty && !locked.state.canCreate)
    }

    @Test(arguments: [ScreenGuideDelegateFailure.refused, .notRunning, .notInstalled, .needsSetup])
    func whereNothingWasStartedItCanBeTriedAgain(failure: ScreenGuideDelegateFailure) async {
        let clock = TestClock(), orders = LockIsolated<[ScreenGuideDelegateOrder]>([])
        let store = makeStore(clock: clock, orders: orders, result: { failure })
        await show(store, clock)
        await store.send(.textChanged("Mine"))
        await store.send(.createTapped)
        await store.receive(\.finished)
        #expect(store.state.stage == .editing && store.state.problem == failure && store.state.text == "Mine")
        // Not with the second half of a double click.
        #expect(!store.state.canCreate)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        #expect(store.state.canCreate)
    }

    /// A second try could start a second agent.
    @Test func nothingLeadsBackFromAnUnclearEnd() async {
        let clock = TestClock(), orders = LockIsolated<[ScreenGuideDelegateOrder]>([]), opened = LockIsolated(0)
        let store = makeStore(clock: clock, orders: orders, opened: opened, result: { .unknown })
        await show(store, clock)
        await store.send(.createTapped)
        await store.receive(\.finished)
        for action in [Feature.Action.appeared, .armed, .reloadTapped, .targetsLoaded(.success(Self.targets)), .textChanged("x"), .projectSelected("p2"), .openOrcaTapped, .createTapped] {
            await store.send(action)
            #expect(store.state.stage == .uncertain)
        }
        await store.finish()
        #expect(orders.value.count == 1 && opened.value == 1)
    }

    @Test func orcaIsStartedAndAskedAgain() async {
        let clock = TestClock(), orders = LockIsolated<[ScreenGuideDelegateOrder]>([]), opened = LockIsolated(0), asked = LockIsolated(0)
        let store = makeStore(clock: clock, orders: orders, opened: opened, targets: {
            asked.withValue { $0 += 1; return $0 } < 3 ? .failure(.notRunning) : .success(Self.targets)
        })
        await show(store, clock)
        #expect(store.state.problem == .notRunning && !store.state.canCreate)
        await store.send(.openOrcaTapped)
        #expect(store.state.stage == .loading)
        await clock.advance(by: Feature.startInterval * 2)
        await store.receive(\.targetsLoaded)
        #expect(opened.value == 1 && store.state.problem == nil && !store.state.canCreate)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        #expect(store.state.canCreate)
    }

    @Test func aChoiceSurvivesAndAShortPressDoesNotStopTheStart() async {
        let clock = TestClock(), orders = LockIsolated<[ScreenGuideDelegateOrder]>([]), asked = LockIsolated(0)
        let store = makeStore(clock: clock, orders: orders, targets: {
            asked.withValue { $0 += 1 }
            return .success(Self.targets)
        }, result: { .notRunning })
        await show(store, clock)
        await store.send(.projectSelected("p2"))
        await store.send(.agentSelected("claude"))
        await store.send(.createTapped)
        await store.receive(\.finished)
        await store.send(.openOrcaTapped)
        await store.send(.appeared)
        #expect(store.state.stage == .loading && asked.value == 1)
        await clock.advance(by: Feature.startInterval)
        await store.receive(\.targetsLoaded)
        #expect(store.state.projectID == "p2" && store.state.agentID == "claude" && !store.state.canCreate)
        await clock.advance(by: ScreenGuideFeature.armDelay)
        await store.receive(\.armed)
        #expect(store.state.canCreate)
    }

    @Test func withoutAnAgentTheListsCanBeReadAgain() async {
        let clock = TestClock(), asked = LockIsolated(0)
        let store = makeStore(clock: clock, orders: LockIsolated([]), targets: {
            .success(asked.withValue { $0 += 1; return $0 } == 1 ? .init(projects: Self.targets.projects, agents: []) : Self.targets)
        })
        await show(store, clock)
        #expect(!store.state.canCreate)
        await store.send(.reloadTapped)
        await store.receive(\.targetsLoaded)
        #expect(store.state.agentID == "codex")
    }

    @Test func unreadableProjectsCanBeReadAgain() async {
        let clock = TestClock(), asked = LockIsolated(0)
        let store = makeStore(clock: clock, orders: LockIsolated([]), targets: {
            asked.withValue { $0 += 1; return $0 } == 1 ? .failure(.unknown) : .success(Self.targets)
        })
        await show(store, clock)
        #expect(store.state.problem == .unknown)
        await store.send(.reloadTapped)
        await store.receive(\.targetsLoaded)
        #expect(store.state.projects.count == 2 && store.state.problem == nil)
    }

    @Test func everyProblemHasAText() {
        for failure in ScreenGuideDelegateFailure.allCases { #expect(ScreenGuideStrings.keys.contains(failure.messageKey)) }
    }
}
