import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

/// The tests look at what is shown and what leaves for the Mac, not at the actions in between.
@MainActor
struct RemoteHomeAssistantFeatureTests {
    private typealias Feature = RemoteHomeAssistantFeature
    private let macID = Feature.State.testMacID
    private let otherMacID = UUID(uuidString: "00000000-0000-0000-0000-000000000702")!
    private let spy = HomeAssistantConnectionSpy()
    private let clock = TestClock()

    private func makeStore(_ state: Feature.State) -> TestStoreOf<Feature> {
        let store = TestStore(initialState: state) { Feature() } withDependencies: {
            $0.uuid = .incrementing
            $0.continuousClock = clock
            $0.remoteConnection.record(to: spy)
        }
        store.exhaustivity = .off
        return store
    }

    private func idle(isEntitled: Bool = true) -> Feature.State {
        var state = Feature.State()
        state.selectedMacID = macID
        state.connectionState = .authenticated
        state.isEntitled = isEntitled
        return state
    }

    private func snapshot(
        _ id: UUID, _ entities: [RemoteHomeAssistantEntity] = RemoteHomeAssistantEntity.home,
        status: RemoteHomeAssistantSnapshot.Status = .connected
    ) -> RemoteHomeAssistantSnapshot {
        .init(subscriptionID: id, status: status, entities: entities)
    }

    /// The Mac's next answer to the running subscription.
    private func receive(
        _ entities: [RemoteHomeAssistantEntity], status: RemoteHomeAssistantSnapshot.Status = .connected,
        in store: TestStoreOf<Feature>
    ) async throws {
        let id = try #require(store.state.subscription?.id)
        await store.send(.connectionEvent(.homeAssistant(macID, snapshot(id, entities, status: status))))
    }

    private func lamp(_ percent: Int) -> RemoteHomeAssistantEntity {
        .fixture(state: percent == 0 ? "off" : "on", brightness: percent)
    }

    private func shownPercent(_ store: TestStoreOf<Feature>) -> Int? {
        store.state.tile(for: "light.desk_lamp", fallbackTitle: nil).percent
    }

    // MARK: Subscription

    @Test func subscribesWhenSomethingIsShownAndTheMacIsConnected() async throws {
        let store = makeStore(idle())
        await store.send(.scopeChanged(.all))
        await store.drain()
        #expect(await spy.scopes == [.all])
        #expect(await spy.subscriptions.last == store.state.subscription)

        // The same scope again is no new subscription.
        await store.send(.scopeChanged(.all))
        await store.drain()
        #expect(await spy.messages.count == 1)
    }

    @Test(arguments: [DashboardFeature.ConnectionState.idle, .connecting, .offline(nil), .revoked])
    func sendsNothingWithoutAConnectionAndSubscribesOnceItIsThere(connection: DashboardFeature.ConnectionState) async {
        var state = idle()
        state.connectionState = connection
        let store = makeStore(state)
        await store.send(.scopeChanged(.all))
        await store.drain()
        #expect(await spy.messages.isEmpty)
        #expect(store.state.subscription == nil)

        await store.send(.connectionEvent(.authenticated(otherMacID)))
        await store.drain()
        #expect(await spy.messages.isEmpty)
        await store.send(.connectionEvent(.authenticated(macID)))
        await store.drain()
        #expect(await spy.scopes == [.all])
    }

    @Test func sendsNothingWithoutASelectedMac() async {
        var state = idle()
        state.selectedMacID = nil
        let store = makeStore(state)
        await store.send(.scopeChanged(.all))
        await store.drain()
        #expect(await spy.messages.isEmpty)
    }

    @Test func aNewScopeReplacesTheSubscriptionUnderANewID() async {
        let store = makeStore(idle())
        await store.send(.scopeChanged(.entities(["light.desk_lamp"])))
        await store.drain()
        await store.send(.scopeChanged(.all(and: ["light.desk_lamp"])))
        await store.drain()
        #expect(await spy.scopes == [.entities(["light.desk_lamp"]), .all(and: ["light.desk_lamp"])])
        #expect(Set(await spy.subscriptions.map(\.id)).count == 2)
        #expect(await spy.subscriptions.last == store.state.subscription)
    }

    @Test func hidingEndsTheSubscriptionAndKeepsWhatWasShown() async {
        let state = Feature.State.live()
        let store = makeStore(state)
        await store.send(.scopeChanged(.none))
        await store.drain()
        #expect(await spy.scopes == [.none])
        #expect(store.state.subscription == nil)
        #expect(store.state.snapshot == state.snapshot)

        // One that was already on its way.
        await store.send(.connectionEvent(.homeAssistant(macID, snapshot(Feature.State.testSubscriptionID, []))))
        #expect(store.state.snapshot == state.snapshot)
    }

    @Test func hidingWithoutASubscriptionSendsNothing() async {
        let store = makeStore(idle())
        await store.send(.scopeChanged(.none))
        await store.drain()
        #expect(await spy.messages.isEmpty)
    }

    @Test func onlySnapshotsOfTheNewestSubscriptionCount() async throws {
        let store = makeStore(idle())
        await store.send(.scopeChanged(.entities(["light.desk_lamp"])))
        await store.drain()
        let first = try #require(store.state.subscription?.id)
        await store.send(.scopeChanged(.all))
        await store.drain()
        let second = try #require(store.state.subscription?.id)

        await store.send(.connectionEvent(.homeAssistant(macID, snapshot(first, [.lamp]))))
        #expect(store.state.snapshot == nil)
        await store.send(.connectionEvent(.homeAssistant(otherMacID, snapshot(second))))
        #expect(store.state.snapshot == nil)
        await store.send(.connectionEvent(.homeAssistant(macID, snapshot(second))))
        #expect(store.state.snapshot == snapshot(second))
        #expect(store.state.snapshotScope == .all)
        // Every further one replaces the one before it.
        await store.send(.connectionEvent(.homeAssistant(macID, snapshot(second, [.plug]))))
        #expect(store.state.snapshot?.entities == [.plug])
    }

    /// Otherwise the few modules of the Customize page would flash up as the complete tab.
    @Test func theModulesOfAPageAreNeverShownAsTheWholeTab() async throws {
        let store = makeStore(.live([.lamp], scope: .entities(["light.desk_lamp"])))
        await store.send(.scopeChanged(.all(and: ["light.desk_lamp"])))
        await store.drain()
        #expect(store.state.page == .loading)
        #expect(store.state.offeredEntities.isEmpty)
        // The module itself stays as it was.
        #expect(store.state.tile(for: "light.desk_lamp", fallbackTitle: nil).status == .ready)

        try await receive([.lamp, .plug], in: store)
        #expect(store.state.offeredEntities == [.lamp, .plug])
        guard case .list = store.state.page else {
            Issue.record("The tab must show the list.")
            return
        }
    }

    @Test func anOlderMacIsAskedToUpdateAndGetsNoCommand() async {
        await spy.fail(with: .init(code: .upgradeRequired, message: ""))
        let store = makeStore(idle())
        await store.send(.scopeChanged(.all))
        await store.drain()
        #expect(store.state.isUpgradeRequired)
        #expect(store.state.page == .needsUpgrade)
        let asked = await spy.messages.count

        await store.send(.actionTapped(entityID: "light.desk_lamp", .turnOn))
        await store.drain()
        #expect(await spy.messages.count == asked)

        // The Mac was updated meanwhile.
        await spy.fail(with: nil)
        await store.send(.connectionEvent(.connecting(macID)))
        #expect(store.state.isUpgradeRequired == false)
        await store.send(.connectionEvent(.authenticated(macID)))
        await store.drain()
        #expect(store.state.isUpgradeRequired == false)
        #expect(await spy.messages.count == asked + 1)
    }

    @Test func aFailedSubscriptionIsTriedAgainWithTheNextConnection() async {
        await spy.fail(with: .init(code: .authenticationFailed, message: "Mac is offline"))
        let store = makeStore(idle())
        await store.send(.scopeChanged(.all))
        await store.drain()
        #expect(store.state.isUpgradeRequired == false)

        await spy.fail(with: nil)
        await store.send(.connectionEvent(.offline(macID, nil)))
        await store.send(.connectionEvent(.authenticated(macID)))
        await store.drain()
        #expect(await spy.scopes == [.all, .all])
    }

    // MARK: Plus

    @Test func withoutPlusTheStateIsVisibleAndEveryActionAsksForPlus() async throws {
        let store = makeStore(idle(isEntitled: false))
        await store.send(.scopeChanged(.all))
        await store.drain()
        try await receive(RemoteHomeAssistantEntity.home, in: store)
        #expect(store.state.tile(for: "light.desk_lamp", fallbackTitle: nil).percent == 40)

        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.receive(.delegate(.plusRequired))
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 70))
        await store.receive(.delegate(.plusRequired))
        // The end of the drag neither sends nor asks again.
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        #expect(store.state.drafts.isEmpty)
        #expect(store.state.pending.isEmpty)
        #expect(await spy.commands.isEmpty)

        // Subscribing unlocks without a new subscription.
        await store.send(.entitlementChanged(true))
        await store.drain()
        #expect(store.state.isEntitled)
        #expect(await spy.messages.count == 1)
    }

    @Test func plusEndingDuringADragSendsNothingMore() async {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 50))
        await store.drain()
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 60))
        #expect(shownPercent(store) == 60)

        await store.send(.entitlementChanged(false))
        #expect(store.state.drafts.isEmpty)
        #expect(shownPercent(store) == 40)
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await clock.advance(by: .seconds(5))
        await store.drain()
        #expect(await spy.actions == [.setBrightness(percent: 50, isFinal: false)])
        #expect(store.state.subscription != nil)
    }

    @Test func plusEndingAlsoHoldsBackWhatStillWaits() async {
        let store = makeStore(.live())
        await spy.hold()
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.send(.actionTapped(entityID: "scene.movie", .run))
        await store.drain()
        await store.send(.entitlementChanged(false))
        await spy.release()
        await store.drain()
        #expect(await spy.actions == [.turnOn])
        #expect(Array(store.state.pending.values) == ["switch.coffee"])
    }

    // MARK: Commands

    @Test(arguments: [
        ("light.desk_lamp", RemoteHomeAssistantCommand.Action.turnOff),
        ("switch.coffee", .turnOn), ("scene.movie", .run), ("button.restart", .press),
    ])
    func aTapSendsOneCommandAndWaitsForItsResult(entityID: String, action: RemoteHomeAssistantCommand.Action) async throws {
        let store = makeStore(.live())
        await store.send(.actionTapped(entityID: entityID, action))
        await store.drain()
        let command = try #require(await spy.commands.first)
        #expect(await spy.commands.count == 1)
        #expect(command.entityID == entityID)
        #expect(command.action == action)
        #expect(store.state.pending == [command.requestID: entityID])
        #expect(store.state.tile(for: entityID, fallbackTitle: nil).isSending)

        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: command.requestID, failure: nil))))
        #expect(store.state.pending.isEmpty)
        #expect(store.state.failures.isEmpty)
        // The switch shows what Home Assistant reports, which has not changed yet.
        #expect(store.state.tile(for: "switch.coffee", fallbackTitle: nil).isOn == false)
        await clock.advance(by: .seconds(20))
        await store.drain()
        #expect(store.state.failures.isEmpty)
        #expect(await spy.commands.count == 1)
    }

    @Test(arguments: [
        ("light.desk_lamp", RemoteHomeAssistantCommand.Action.run), ("switch.coffee", .press), ("scene.movie", .turnOn),
        ("button.restart", .run), ("sensor.temperature", .turnOn), ("light.unknown", .turnOn),
        ("light.desk_lamp", .setBrightness(percent: 5, isFinal: true)), ("switch.coffee", .unsupported),
    ])
    func whatDoesNotFitTheEntityIsNotSent(entityID: String, action: RemoteHomeAssistantCommand.Action) async {
        let store = makeStore(.live())
        await store.send(.actionTapped(entityID: entityID, action))
        await store.drain()
        #expect(await spy.messages.isEmpty)
        #expect(store.state.pending.isEmpty)
    }

    @Test(arguments: [
        RemoteHomeAssistantSnapshot.Status.notConfigured, .connecting, .offline, .needsAttention,
    ])
    func nothingIsSentWhileHomeAssistantIsNotConnected(status: RemoteHomeAssistantSnapshot.Status) async {
        let store = makeStore(.live(status: status))
        #expect(store.state.canOperate("switch.coffee") == false)
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 10))
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        #expect(await spy.messages.isEmpty)
        #expect(store.state.drafts.isEmpty)
    }

    @Test func theMacDecidesWhatCanBeOperated() {
        let unavailable = RemoteHomeAssistantEntity.fixture("switch.old", state: "unavailable", control: .toggle, canOperate: false)
        let state = Feature.State.live(RemoteHomeAssistantEntity.home + [unavailable])
        #expect(state.canOperate("light.desk_lamp"))
        #expect(state.canOperate("scene.movie"))
        #expect(state.canOperate("switch.old") == false)
        #expect(state.canOperate("sensor.temperature") == false)
        #expect(state.canOperate("switch.nowhere") == false)
        var offline = state
        offline.connectionState = .offline(nil)
        #expect(offline.canOperate("light.desk_lamp") == false)
        // Plus is not part of it, so that a tap can ask for it.
        var free = state
        free.isEntitled = false
        #expect(free.canOperate("light.desk_lamp"))
    }

    @Test func aResultAffectsOnlyItsOwnRequest() async throws {
        let store = makeStore(.live())
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.send(.actionTapped(entityID: "scene.movie", .run))
        await store.drain()
        let commands = await spy.commands
        try #require(commands.count == 2)

        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: UUID(), failure: .rejected))))
        await store.send(.connectionEvent(.homeAssistantResult(otherMacID, .init(requestID: commands[0].requestID, failure: .rejected))))
        #expect(store.state.failures.isEmpty)
        #expect(store.state.pending.count == 2)

        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: commands[0].requestID, failure: .rejected))))
        #expect(store.state.failures == ["switch.coffee": .rejected])
        #expect(store.state.pending == [commands[1].requestID: "scene.movie"])
    }

    @Test func aFailureStaysUntilTheNextCommandOfTheEntity() async {
        var state = Feature.State.live()
        state.failures = ["switch.coffee": .rejected, "scene.movie": .unconfirmed]
        let store = makeStore(state)
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        #expect(store.state.failures == ["scene.movie": .unconfirmed])
    }

    /// The wish that failed is no longer the one of the user.
    @Test func aFailureIsNotShownWhileANewerCommandOfTheEntityWaits() async throws {
        let store = makeStore(.live())
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOff))
        await store.drain()
        let commands = await spy.commands
        try #require(commands.map(\.action) == [.turnOn, .turnOff])
        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: commands[0].requestID, failure: .rejected))))
        #expect(store.state.failures.isEmpty)
        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: commands[1].requestID, failure: .unavailable))))
        #expect(store.state.failures == ["switch.coffee": .unavailable])
    }

    @Test func withoutAResultACommandIsUnconfirmedAfterTenSeconds() async throws {
        let store = makeStore(.live())
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.drain()
        let command = try #require(await spy.commands.first)
        await clock.advance(by: .milliseconds(9_900))
        await store.drain()
        #expect(store.state.failures.isEmpty)
        #expect(store.state.pending.count == 1)
        await clock.advance(by: .milliseconds(200))
        await store.drain()
        #expect(store.state.failures == ["switch.coffee": .unconfirmed])
        #expect(store.state.pending.isEmpty)

        // Too late, and never sent again.
        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: command.requestID, failure: .rejected))))
        #expect(store.state.failures == ["switch.coffee": .unconfirmed])
        #expect(await spy.commands.count == 1)
    }

    @Test func aCommandThatCouldNotBeSentIsUnconfirmed() async {
        await spy.fail(with: .init(code: .authenticationFailed, message: "Mac is offline"))
        let store = makeStore(.live())
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.drain()
        #expect(store.state.failures == ["switch.coffee": .unconfirmed])
        #expect(store.state.pending.isEmpty)
    }

    @Test func atMostAsManyCommandsWaitAsTheMacAccepts() async {
        let limit = RemoteHomeAssistantLimits.pendingCommands
        let entities = (0...limit).map { RemoteHomeAssistantEntity.fixture("switch.plug_\($0)", control: .toggle) }
        let store = makeStore(.live(entities))
        for entity in entities { await store.send(.actionTapped(entityID: entity.id, .turnOn)) }
        await store.drain()
        await store.drain()
        #expect(store.state.pending.count == limit)
        #expect(store.state.failures == ["switch.plug_\(limit)": .rejected])
        #expect(await spy.commands.count <= limit)
        #expect(await spy.commands.contains { $0.entityID == "switch.plug_\(limit)" } == false)
    }

    // MARK: Order

    @Test func messagesLeaveOneAfterTheOther() async {
        let store = makeStore(.live())
        await spy.hold()
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOff))
        await store.send(.scopeChanged(.none))
        await store.send(.scopeChanged(.entities(["switch.coffee"])))
        await store.drain()
        #expect(await spy.messages.count == 1)
        await spy.release()
        await store.drain()
        #expect(await spy.mostAtOnce == 1)
        #expect(await spy.actions == [.turnOn, .turnOff])
        // A scope that was replaced before it left may be skipped. The newest is always the last one.
        #expect(await spy.subscriptions.last == store.state.subscription)
        #expect(await spy.scopes.last == .entities(["switch.coffee"]))
    }

    @Test func onASlowNetworkOnlyTheNewestValueOfADragWaits() async {
        let store = makeStore(.live())
        await spy.hold()
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 50))
        await store.drain()
        for percent in [55.0, 60, 65] {
            await clock.advance(by: Feature.throttle)
            await store.drain()
            await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: percent))
        }
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        await spy.release()
        await store.drain()
        #expect(await spy.actions == [
            .setBrightness(percent: 50, isFinal: false), .setBrightness(percent: 65, isFinal: true),
        ])
    }

    @Test func whatTimedOutBeforeItLeftIsNeverSent() async {
        let store = makeStore(.live())
        await spy.hold()
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.send(.actionTapped(entityID: "scene.movie", .run))
        await store.drain()
        await clock.advance(by: .seconds(11))
        await store.drain()
        #expect(store.state.failures == ["switch.coffee": .unconfirmed, "scene.movie": .unconfirmed])
        await spy.release()
        await store.drain()
        #expect(await spy.actions == [.turnOn])
    }

    // MARK: Brightness

    @Test func aDragSendsAtMostEvery150MillisecondsAndAlwaysItsLastValue() async {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 50))
        await store.drain()
        #expect(await spy.actions == [.setBrightness(percent: 50, isFinal: false)])
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 55))
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 60))
        await clock.advance(by: .milliseconds(140))
        await store.drain()
        #expect(await spy.actions.count == 1)
        await clock.advance(by: .milliseconds(20))
        await store.drain()
        #expect(await spy.actions == [.setBrightness(percent: 50, isFinal: false), .setBrightness(percent: 60, isFinal: false)])

        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 61))
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        #expect(await spy.actions.last == .setBrightness(percent: 61, isFinal: true))
        await clock.advance(by: .milliseconds(500))
        await store.drain()
        #expect(await spy.actions.count == 3)
    }

    /// The Mac needs the end of the drag, even if it already has the value.
    @Test func theLastValueIsSentAsFinalEvenIfItWasSentBefore() async {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 50))
        await store.drain()
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        #expect(await spy.actions == [.setBrightness(percent: 50, isFinal: false), .setBrightness(percent: 50, isFinal: true)])
        #expect(Array(store.state.pending.values) == ["light.desk_lamp"])
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        #expect(await spy.actions.count == 2)
    }

    @Test(arguments: [(-5.0, 0), (0.4, 0), (49.6, 50), (250, 100)])
    func valuesAreWholePercentWithinTheRange(value: Double, percent: Int) async {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: value))
        await store.drain()
        #expect(shownPercent(store) == percent)
        #expect(await spy.actions == [.setBrightness(percent: percent, isFinal: false)])
    }

    @Test func onlyADimmableLightTakesABrightness() async {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "switch.coffee", percent: 50))
        await store.send(.brightnessChanged(entityID: "light.unknown", percent: 50))
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: .nan))
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: .infinity))
        await store.drain()
        #expect(store.state.drafts.isEmpty)
        #expect(await spy.messages.isEmpty)
    }

    @Test func theSliderDoesNotJumpBackDuringOrAfterADrag() async throws {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        try await receive([lamp(45)], in: store)
        #expect(shownPercent(store) == 80)
        // Also if the Mac reports the very value during the drag.
        try await receive([lamp(80)], in: store)
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 90))
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        // A lamp with a transition passes through these.
        try await receive([lamp(60)], in: store)
        #expect(shownPercent(store) == 90)
        try await receive([lamp(87)], in: store)
        #expect(shownPercent(store) == 90)
        try await receive([lamp(88)], in: store)
        #expect(store.state.drafts.isEmpty)
        #expect(shownPercent(store) == 88)
    }

    /// A lamp at 1 % is not off.
    @Test func zeroIsOnlyReachedByALampThatIsOff() async throws {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 0))
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        try await receive([lamp(1)], in: store)
        #expect(shownPercent(store) == 0)
        #expect(store.state.drafts.isEmpty == false)
        try await receive([lamp(0)], in: store)
        #expect(store.state.drafts.isEmpty)
    }

    @Test func aReleasedValueTheMacNeverReportsIsGivenUpAfterThreeSeconds() async {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await clock.advance(by: .milliseconds(2_900))
        await store.drain()
        #expect(shownPercent(store) == 80)
        await clock.advance(by: .milliseconds(200))
        await store.drain()
        #expect(shownPercent(store) == 40)
        #expect(store.state.failures.isEmpty)
    }

    /// The Mac reported the value while the finger was still down, so no newer report ends the draft.
    @Test func aConfirmedValueThatWasReportedBeforeIsNotHeldForThreeSeconds() async throws {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        try await receive([lamp(80)], in: store)
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        let final = try #require(await spy.commands.last)
        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: final.requestID, failure: nil))))
        await store.drain()
        // An older state may still be on its way.
        #expect(store.state.drafts.isEmpty == false)
        await clock.advance(by: .milliseconds(500))
        await store.drain()
        #expect(store.state.drafts.isEmpty)
        try await receive([lamp(15)], in: store)
        #expect(shownPercent(store) == 15)
    }

    @Test func aNewDragIsNotEndedByTheTimeOfTheOneBefore() async {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await clock.advance(by: .milliseconds(2_500))
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 20))
        await clock.advance(by: .milliseconds(700))
        await store.drain()
        #expect(shownPercent(store) == 20)
        #expect(store.state.drafts["light.desk_lamp"]?.isDragging == true)
    }

    @Test func aFailedFinalValueGivesWayToTheStateOfTheMac() async throws {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        let final = try #require(await spy.commands.last)
        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: final.requestID, failure: .rejected))))
        #expect(shownPercent(store) == 40)
        #expect(store.state.failures == ["light.desk_lamp": .rejected])
    }

    @Test func aFailureDoesNotTakeTheSliderFromTheFinger() async throws {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await store.drain()
        let final = try #require(await spy.commands.last)
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 30))
        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: final.requestID, failure: .rejected))))
        #expect(shownPercent(store) == 30)
    }

    /// The Mac has the same rule, so both end the drag.
    @Test func aDragWhoseEndIsLostEndsByItself() async {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        await clock.advance(by: .milliseconds(900))
        await store.drain()
        #expect(store.state.drafts["light.desk_lamp"]?.isDragging == true)
        await clock.advance(by: .milliseconds(200))
        await store.drain()
        #expect(store.state.drafts["light.desk_lamp"]?.isDragging == false)
        #expect(await spy.actions.last == .setBrightness(percent: 80, isFinal: true))
    }

    @Test func aLightThatIsGoneLosesItsDraft() async throws {
        let store = makeStore(.live())
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        try await receive([.plug], in: store)
        #expect(store.state.drafts.isEmpty)
        await store.send(.brightnessCommitted(entityID: "light.desk_lamp"))
        await clock.advance(by: .seconds(1))
        await store.drain()
        #expect(await spy.actions.contains { if case .setBrightness(_, isFinal: true) = $0 { true } else { false } } == false)
    }

    // MARK: Leaving

    @Test func hidingEndsDragsButWaitsForResults() async throws {
        let store = makeStore(.live())
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        await store.drain()
        let command = try #require(await spy.commands.first)
        await store.send(.scopeChanged(.none))
        #expect(store.state.drafts.isEmpty)
        #expect(store.state.needsConnectionEvents)
        await store.send(.connectionEvent(.homeAssistantResult(macID, .init(requestID: command.requestID, failure: .rejected))))
        #expect(store.state.failures == ["switch.coffee": .rejected])
        #expect(store.state.needsConnectionEvents == false)
    }

    @Test func connectionEventsAreNeededWhileSomethingIsShown() {
        #expect(Feature.State.live().needsConnectionEvents)
        var waiting = idle()
        #expect(waiting.needsConnectionEvents == false)
        // Also before the connection is there.
        waiting.connectionState = .offline(nil)
        waiting.scope = .all
        #expect(waiting.needsConnectionEvents)
    }

    @Test(arguments: [0, 1, 2, 3])
    func aLostConnectionForgetsTheDataAndLeavesCommandsUnconfirmed(kind: Int) async {
        func event(_ id: UUID) -> RemoteConnectionEvent {
            switch kind {
            case 0: .offline(id, nil)
            case 1: .connecting(id)
            case 2: .revoked(id)
            default: .sessionStarted(id, UUID())
            }
        }
        let store = makeStore(.live())
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.send(.brightnessChanged(entityID: "light.desk_lamp", percent: 80))
        await store.drain()
        let sent = await spy.messages.count
        // There is one connection: only a session of another Mac says that this one has lost it.
        if kind != 3 {
            await store.send(.connectionEvent(event(otherMacID)))
            #expect(store.state.snapshot != nil)
        }

        await store.send(.connectionEvent(event(macID)))
        #expect(store.state.snapshot == nil)
        #expect(store.state.subscription == nil)
        #expect(store.state.drafts.isEmpty)
        #expect(store.state.pending.isEmpty)
        // The result can no longer come, and it may have worked.
        #expect(store.state.failures == ["switch.coffee": .unconfirmed])
        #expect(store.state.page == .macOffline)
        await clock.advance(by: .seconds(20))
        await store.drain()
        #expect(await spy.messages.count == sent)
        #expect(store.state.scope == .all)
    }

    /// Pairing connects another Mac before it is selected. What still waits must not reach it.
    @Test func aSessionOfAnotherMacDropsWhatWaits() async {
        let store = makeStore(.live())
        await spy.hold()
        await store.send(.actionTapped(entityID: "scene.movie", .run))
        await store.send(.actionTapped(entityID: "switch.coffee", .turnOn))
        await store.drain()
        #expect(await spy.actions == [.run])
        await store.send(.connectionEvent(.sessionStarted(otherMacID, UUID())))
        #expect(store.state.connectionState == .offline(nil))
        #expect(store.state.outbox.isEmpty)
        await spy.release()
        await store.drain()
        #expect(await spy.actions == [.run])
    }

    @Test func clearingForgetsEverythingOfTheMac() {
        var state = Feature.State.live()
        state.drafts = ["light.desk_lamp": .init(percent: 3, isDragging: true)]
        state.pending = [UUID(): "switch.coffee"]
        state.failures = ["scene.movie": .rejected]
        state.isUpgradeRequired = true
        state.searchQuery = "lamp"
        state.collapsedSections = ["Office"]
        state.clearLiveData()

        var expected = Feature.State()
        expected.selectedMacID = macID
        expected.connectionState = .authenticated
        expected.isEntitled = true
        expected.scope = .all
        #expect(state == expected)
    }

    @Test func searchAndCollapsedAreasAreKeptInTheState() async {
        let store = makeStore(.live())
        await store.send(.searchQueryChanged("lamp"))
        #expect(store.state.searchQuery == "lamp")
        await store.send(.sectionToggled("Office"))
        await store.send(.sectionToggled(nil))
        #expect(store.state.collapsedSections == ["Office", nil])
        await store.send(.sectionToggled("Office"))
        #expect(store.state.collapsedSections == [nil])
    }
}
