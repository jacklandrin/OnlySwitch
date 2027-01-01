import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

/// The signal that makes Only Control read the list of entities again.
@MainActor
struct HomeAssistantCatalogChangesTests {
    private let clock = TestClock()
    private let fake = FakeHomeAssistant()
    private let count = LockIsolated(0)
    private let lamp: HomeAssistantEntity

    init() throws {
        lamp = try makeEntity("light.lamp", name: "Lamp")
    }

    /// A connected session with the lamp, whose changes are counted from now on.
    private func makeStore() throws -> (store: StoreOf<HomeAssistantFeature>, counting: Task<Void, Never>) {
        var state = HomeAssistantFeature.State(server: try server("ha.local"))
        state.home.entities = [lamp.id: lamp]
        state.phase = .connected
        let store = Store(initialState: state) {
            HomeAssistantFeature()
        } withDependencies: {
            fake.install(in: &$0, clock: clock)
        }
        let changes = HomeAssistantFeature.catalogChanges(of: store)
        let counting = Task { [count] in
            for await _ in changes { count.withValue { $0 += 1 } }
        }
        return (store, counting)
    }

    private func report(_ event: HomeAssistantUpdate.Event, to store: StoreOf<HomeAssistantFeature>) {
        store.send(.update(.init(generation: store.generation, event: event)))
    }

    /// The tab list follows the ticks without a new `catalogRevision`.
    @Test func everyTickIsAChange() async throws {
        let (store, counting) = try makeStore()
        defer { counting.cancel() }
        store.send(.entitySelectionToggled(lamp.id))
        await reached("Ticked") { count.value == 1 }
        store.send(.entitySelectionToggled(lamp.id))
        await reached("Unticked") { count.value == 2 }
    }

    @Test func namesEntitiesAndTheServerAreChanges() async throws {
        let (store, counting) = try makeStore()
        defer { counting.cancel() }
        var renamed = lamp
        renamed.name = "Other"
        report(.changed([renamed], removed: []), to: store)
        await reached("Renamed") { count.value == 1 }
        report(.changed([], removed: [lamp.id]), to: store)
        await reached("Removed") { count.value == 2 }
        store.send(.settings(.delegate(.serverChanged(nil))))
        await reached("Without a server") { count.value == 3 }
    }

    /// Home Assistant reports states up to four times per second.
    @Test func statesPhasesAndTheSettingsListAreNoChanges() async throws {
        let (store, counting) = try makeStore()
        defer { counting.cancel() }
        var lit = lamp
        lit.state = .on
        report(.changed([lit], removed: []), to: store)
        report(.phase(.waiting(attempt: 1, .unreachable)), to: store)
        report(.replaced([lamp]), to: store)
        report(.phase(.connected), to: store)
        store.send(.queryChanged("lamp"))
        store.send(.showsHiddenChanged(true))
        await letWorkRun(clock)
        #expect(count.value == 0)
        // Proves that the stream was alive.
        store.send(.entitySelectionToggled(lamp.id))
        await reached("Ticked") { count.value == 1 }
    }

    @Test func changesThatWereNotReadYetBecomeOne() async throws {
        let (store, counting) = try makeStore()
        defer { counting.cancel() }
        // Nothing can run in between, because these are synchronous.
        for _ in 0..<3 { store.send(.entitySelectionToggled(lamp.id)) }
        await reached("Ticked") { count.value > 0 }
        await letWorkRun(clock)
        #expect(count.value == 1)
    }
}
