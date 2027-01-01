import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

/// Hosts, connection, server changes and the home. Commands are in `HomeAssistantCommandFeatureTests`.
@MainActor
struct HomeAssistantFeatureTests {
    private let clock = TestClock()
    private let fake = FakeHomeAssistant()
    private let hostID = UUID()

    private func makeStore(_ state: HomeAssistantFeature.State) -> TestStoreOf<HomeAssistantFeature> {
        let store = TestStore(initialState: state) {
            HomeAssistantFeature()
        } withDependencies: {
            fake.install(in: &$0, clock: clock)
        }
        store.exhaustivity = .off
        return store
    }

    /// A store whose first host has opened a connection that reported `events`.
    private func openStore(_ events: HomeAssistantUpdate.Event...) async throws -> TestStoreOf<HomeAssistantFeature> {
        let store = makeStore(.init(server: try server("ha.local")))
        await store.send(.appeared(hostID: hostID))
        try #require(await reached("The first host connects") { fake.connections.count == 1 })
        for event in events {
            fake.report(event)
            await store.receive(\.update)
        }
        return store
    }

    private func leaveForGood(_ store: TestStoreOf<HomeAssistantFeature>) async {
        await store.send(.disappeared(hostID: hostID))
        await clock.advance(by: .seconds(30))
        await store.receive(\.lingerEnded)
    }

    // MARK: - Hosts

    @Test func aServerIsIdleUntilSomethingShowsIt() throws {
        #expect(HomeAssistantFeature.State(server: try server("ha.local")).phase == .idle)
        #expect(HomeAssistantFeature.State().phase == .notConfigured)
    }

    @Test func onlyTheFirstHostConnects() async throws {
        let store = try await openStore(.phase(.connecting))
        await store.send(.appeared(hostID: UUID()))
        await letWorkRun(clock)
        #expect(fake.connections.map(\.origin) == ["http://ha.local"])
        #expect(store.state.generation == fake.connections.first?.generation)
        #expect(store.state.phase == .connecting)
    }

    @Test func withoutAServerNothingConnects() async {
        let store = makeStore(.init())
        await store.send(.appeared(hostID: hostID))
        await letWorkRun(clock)
        #expect(fake.events.isEmpty)
        #expect(store.state.hosts == [hostID])
        #expect(store.state.phase == .notConfigured)
    }

    @Test func theLastHostDisconnectsAfter30Seconds() async throws {
        let lamp = try makeEntity("light.lamp", state: .on)
        let store = try await openStore(.phase(.connected), .replaced([lamp]))
        let other = UUID()
        await store.send(.appeared(hostID: other))
        await store.send(.disappeared(hostID: hostID))
        await clock.advance(by: .seconds(60))
        #expect(fake.disconnected.isEmpty, "A host is left")

        await store.send(.disappeared(hostID: other))
        await clock.advance(by: .milliseconds(29_999))
        #expect(fake.disconnected.isEmpty)
        await clock.advance(by: .milliseconds(1))
        await store.receive(\.lingerEnded)
        await reached("The connection ends") { fake.disconnected.count == 1 }
        #expect(store.state.phase == .idle)
        #expect(store.state.home.entities[lamp.id] == lamp, "The last values stay")
    }

    @Test func aHostWithin30SecondsKeepsTheConnection() async throws {
        let store = try await openStore(.phase(.connected))
        await store.send(.disappeared(hostID: hostID))
        await clock.advance(by: .seconds(20))
        await store.send(.appeared(hostID: hostID))
        await clock.advance(by: .seconds(60))
        // The end of the wait may already be on its way when a host appears.
        await store.send(.lingerEnded)
        await letWorkRun(clock)
        #expect(fake.connections.count == 1)
        #expect(fake.disconnected.isEmpty)
        #expect(store.state.phase == .connected)
    }

    @Test func aLaterHostConnectsAgainWithANewGeneration() async throws {
        let store = try await openStore(.phase(.connected))
        await leaveForGood(store)
        await store.send(.appeared(hostID: hostID))
        try #require(await reached("The host connects again") { fake.connections.count == 2 })
        #expect(fake.connections[1].generation > fake.connections[0].generation)
        #expect(store.state.generation == fake.connections[1].generation)
    }

    // MARK: - Retrying

    /// Home Assistant can ban an address after failed logins, so reopening a tab must not log in again.
    @Test(arguments: [HomeAssistantPhase.authenticationFailed, .failed(.certificate)])
    func reopeningDoesNotRepeatAFailureOnlyTheUserCanSolve(phase: HomeAssistantPhase) async throws {
        let store = try await openStore(.phase(phase))
        await leaveForGood(store)
        #expect(store.state.phase == phase)
        await store.send(.appeared(hostID: hostID))
        await letWorkRun(clock)
        #expect(fake.connections.count == 1)
        #expect(store.state.phase == phase)

        await store.send(.retryTapped)
        await reached("Retry connects") { fake.connections.count == 2 }
    }

    @Test func retryUsesTheOpenConnection() async throws {
        let store = try await openStore(.phase(.authenticationFailed))
        await store.send(.retryTapped)
        await reached("Retry reaches the connection") { fake.events.contains(.retried) }
        #expect(fake.connections.count == 1)
    }

    // MARK: - Updates

    @Test func updatesOfAnOlderGenerationAreDropped() async throws {
        let lamp = try makeEntity("light.lamp", state: .on)
        var state = HomeAssistantFeature.State(server: try server("ha.local"))
        state.generation = 5
        state.hosts = [hostID]
        let store = makeStore(state)
        await store.send(.update(.init(generation: 4, event: .replaced([lamp]))))
        #expect(store.state.home.entities.isEmpty)
        await store.send(.update(.init(generation: 5, event: .replaced([lamp]))))
        #expect(store.state.home.entities == [lamp.id: lamp])
    }

    @Test func changesAreMergedIntoTheHome() async throws {
        let lamp = try makeEntity("light.lamp"), pump = try makeEntity("switch.pump"), fan = try makeEntity("fan.fan")
        let store = try await openStore(.phase(.connected), .replaced([lamp, pump]))
        let area = HomeAssistantArea(id: "office", name: "Office")
        var lit = lamp
        lit.state = .on
        for event: HomeAssistantUpdate.Event in [
            .registry(.init(areas: ["office": area])), .changed([lit, fan], removed: [pump.id]),
        ] {
            fake.report(event)
            await store.receive(\.update)
        }
        #expect(store.state.home.entities == [lamp.id: lit, fan.id: fan])
        #expect(store.state.home.areas == ["office": area])

        fake.report(.replaced([pump]))
        await store.receive(\.update)
        #expect(store.state.home.entities == [pump.id: pump], "Entities missing after a reconnect are gone")
    }

    @Test func entitiesStayButCannotBeOperatedAfterALoss() async throws {
        let lamp = try makeEntity("light.lamp", state: .on)
        let store = try await openStore(.phase(.connected), .replaced([lamp]))
        #expect(store.state.canOperate(lamp.id))
        fake.report(.phase(.waiting(attempt: 1, .unreachable)))
        await store.receive(\.update)
        #expect(store.state.home.entities == [lamp.id: lamp])
        #expect(!store.state.canOperate(lamp.id))
    }

    // MARK: - Catalog revision

    private enum CatalogChange: CaseIterable {
        case added, removed, renamed, moved, becameDimmable, areaRenamed, deviceRenamed
    }

    private func catalogStore() throws -> (TestStoreOf<HomeAssistantFeature>, HomeAssistantEntity) {
        let lamp = try makeEntity("light.lamp", state: .on, colorModes: ["onoff"], area: "office", device: "dev")
        var state = HomeAssistantFeature.State(server: try server("ha.local"))
        state.generation = 1
        state.phase = .connected
        state.hosts = [hostID]
        state.home = HomeAssistantHome(
            entities: [lamp.id: lamp],
            devices: ["dev": .init(id: "dev", name: "Lamp")],
            areas: ["office": .init(id: "office", name: "Office")]
        )
        return (makeStore(state), lamp)
    }

    @Test(arguments: CatalogChange.allCases)
    private func theCatalogRevisionRisesWith(change: CatalogChange) async throws {
        let (store, lamp) = try catalogStore()
        var changed = lamp
        let event: HomeAssistantUpdate.Event
        switch change {
        case .added:
            event = .changed([try makeEntity("switch.new")], removed: [])
        case .removed:
            event = .changed([], removed: [lamp.id])
        case .renamed:
            changed.name = "Another Name"
            event = .changed([changed], removed: [])
        case .moved:
            changed.areaID = "kitchen"
            event = .changed([changed], removed: [])
        case .becameDimmable:
            changed.attributes.supportedColorModes = ["brightness"]
            event = .changed([changed], removed: [])
        case .areaRenamed:
            event = .registry(.init(
                devices: store.state.home.devices, areas: ["office": .init(id: "office", name: "Study")]
            ))
        case .deviceRenamed:
            event = .registry(.init(
                devices: ["dev": .init(id: "dev", name: "Desk")], areas: store.state.home.areas
            ))
        }
        let before = store.state.catalogRevision
        await store.send(.update(.init(generation: 1, event: event)))
        #expect(store.state.catalogRevision > before)
    }

    @Test func plainStateChangesAndReconnectsKeepTheCatalogRevision() async throws {
        let (store, lamp) = try catalogStore()
        let before = store.state.catalogRevision
        var changed = lamp
        changed.state = .off
        var relit = lamp
        relit.attributes.brightness = 12
        for event: HomeAssistantUpdate.Event in [
            .changed([changed], removed: []),
            .phase(.waiting(attempt: 1, .unreachable)), .phase(.connected),
            .registry(.init(devices: store.state.home.devices, areas: store.state.home.areas)),
            .replaced([relit]),
        ] {
            await store.send(.update(.init(generation: 1, event: event)))
        }
        #expect(store.state.home.entities == [lamp.id: relit], "The updates arrived")
        #expect(store.state.phase == .connected)
        #expect(store.state.catalogRevision == before)
    }

    /// Sorting a large home for every batch would block the main thread four times per second.
    @Test func theSettingsListFollowsTheCatalogButNotTheStates() async throws {
        let lamp = try makeEntity("light.lamp", name: "Lamp"), signal = try makeEntity("sensor.signal", name: "Signal")
        var state = HomeAssistantFeature.State(server: try server("ha.local"))
        state.generation = 1
        let store = Store(initialState: state) { HomeAssistantFeature() } withDependencies: { fake.install(in: &$0, clock: clock) }
        func ids() -> [HomeAssistantEntityID] { store.settingsSections.flatMap(\.groups).flatMap(\.entities).map(\.id) }
        func report(_ event: HomeAssistantUpdate.Event) { store.send(.update(.init(generation: 1, event: event))) }
        report(.replaced([lamp, signal]))
        #expect(ids() == [lamp.id, signal.id])

        let isInvalidated = LockIsolated(false)
        withObservationTracking { _ = store.settingsSections } onChange: { isInvalidated.setValue(true) }
        var lit = lamp
        lit.state = .on
        report(.changed([lit], removed: []))
        #expect(store.home.entities[lamp.id] == lit)
        #expect(!isInvalidated.value)

        var hidden = signal
        hidden.isHiddenByDefault = true
        report(.changed([hidden], removed: []))
        #expect(isInvalidated.value)
        #expect(ids() == [lamp.id])
        store.send(.showsHiddenChanged(true))
        #expect(ids() == [lamp.id, signal.id])
        store.send(.queryChanged("sig"))
        #expect(ids() == [signal.id])
        store.send(.settings(.delegate(.serverChanged(nil))))
        #expect(store.settingsSections.isEmpty)
    }

    // MARK: - Server changes

    private func change(_ store: TestStoreOf<HomeAssistantFeature>, to server: HomeAssistantServer?) async {
        await store.send(.settings(.delegate(.serverChanged(server))))
    }

    @Test func anotherServerReplacesTheConnectionAndClearsTheHome() async throws {
        let store = try await openStore(.phase(.connected), .replaced([try makeEntity("light.lamp")]))
        let old = store.state.generation
        await change(store, to: try server("https://other.example"))
        try #require(await reached("The new server is connected") { fake.connections.count == 2 })
        await reached("The old connection ends") { fake.disconnected == [old] }
        #expect(fake.connections[1].origin == "https://other.example")
        #expect(store.state.server?.origin == "https://other.example")
        #expect(store.state.generation > old)
        #expect(store.state.home == HomeAssistantHome())
    }

    @Test func aNewTokenForTheSameServerConnectsAgainAndKeepsTheHome() async throws {
        let lamp = try makeEntity("light.lamp")
        let store = try await openStore(.phase(.connected), .replaced([lamp]), .phase(.authenticationFailed))
        await change(store, to: try server("ha.local"))
        try #require(await reached("The new token is used") { fake.connections.count == 2 })
        #expect(fake.connections[1].generation > fake.connections[0].generation)
        #expect(store.state.home.entities == [lamp.id: lamp])
    }

    @Test func removingTheServerClearsEverythingForGood() async throws {
        let store = try await openStore(.phase(.connected), .replaced([try makeEntity("light.lamp")]))
        let revision = store.state.catalogRevision
        await change(store, to: nil)
        await reached("The connection ends") { fake.disconnected.count == 1 }
        #expect(store.state.server == nil)
        #expect(store.state.phase == .notConfigured)
        #expect(store.state.home == HomeAssistantHome())
        #expect(store.state.catalogRevision > revision, "Placed modules have to notice")

        await store.send(.appeared(hostID: UUID()))
        await store.send(.retryTapped)
        await letWorkRun(clock)
        #expect(fake.connections.count == 1)
    }

    @Test func aServerSavedWithoutAHostWaitsForOne() async throws {
        let store = makeStore(.init())
        await change(store, to: try server("ha.local"))
        await letWorkRun(clock)
        #expect(store.state.phase == .idle)
        #expect(fake.connections.isEmpty)
        await store.send(.appeared(hostID: hostID))
        await reached("The host connects") { fake.connections.count == 1 }
    }

    /// The settings page is part of this feature, so a saved server reaches the connection by itself.
    @Test func connectingOnTheSettingsPageOpensTheConnection() async throws {
        let store = makeStore(.init())
        await store.send(.appeared(hostID: hostID))
        await store.send(.settings(.addressChanged("ha.local")))
        await store.send(.settings(.tokenChanged("secret-token")))
        await store.send(.settings(.connectTapped))
        try #require(await reached("The saved server is connected") { fake.connections.count == 1 })
        #expect(fake.connections[0].origin == "http://ha.local")
        await store.skipReceivedActions()
        #expect(!String(reflecting: store.state).contains("secret-token"))
    }

    // MARK: - Options

    @Test func showingHiddenEntitiesIsStored() async throws {
        let hidden = try makeEntity("sensor.signal", hidden: true)
        var state = HomeAssistantFeature.State(server: try server("ha.local"))
        state.home.entities = [hidden.id: hidden]
        let store = makeStore(state)
        await store.send(.showsHiddenChanged(true))
        #expect(store.state.showsHidden)
        await reached("The choice is stored") { fake.events == [.showsHiddenStored(true)] }
    }

    @Test func refreshReachesAnOpenConnection() async throws {
        let store = try await openStore(.phase(.connected))
        await store.send(.refreshTapped)
        await reached("The registries are read again") { fake.events.contains(.refreshed) }
    }
}
