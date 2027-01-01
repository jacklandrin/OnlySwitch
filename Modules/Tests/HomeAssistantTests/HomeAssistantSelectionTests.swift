import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

/// Which entities the tab shows, and the two lists that depend on it.
@MainActor
struct HomeAssistantSelectionTests {
    private typealias Section = HomeAssistantSection.Kind

    private let clock = TestClock()
    private let fake = FakeHomeAssistant()
    private let office = Section.area(id: "office"), kitchen = Section.area(id: "kitchen")

    /// A device with entities in two areas, one of them hidden, and a lamp without a device.
    private let lamp, pump, signal, remote, loose: HomeAssistantEntity

    init() throws {
        lamp = try makeEntity("light.lamp", name: "Lamp", area: "office", device: "dev")
        pump = try makeEntity("switch.pump", name: "Pump", area: "office", device: "dev")
        signal = try makeEntity("sensor.signal", name: "Signal", area: "office", device: "dev", hidden: true)
        remote = try makeEntity("switch.remote", name: "Remote", area: "kitchen", device: "dev")
        loose = try makeEntity("light.loose", name: "Loose", area: "office")
    }

    private var registry: HomeAssistantUpdate.Event {
        .registry(.init(
            devices: ["dev": .init(id: "dev", name: "Device")],
            areas: ["office": .init(id: "office", name: "Office"), "kitchen": .init(id: "kitchen", name: "Kitchen")]
        ))
    }

    /// Not a `TestStore`: `send` returns at once, so what has happened after it happened synchronously.
    private func makeStore(
        selected: Set<HomeAssistantEntityID> = [], showsHidden: Bool = false, isKnown: Bool = true
    ) throws -> StoreOf<HomeAssistantFeature> {
        var state = HomeAssistantFeature.State(
            server: try server("ha.local"), showsHidden: showsHidden, selected: selected
        )
        state.generation = 1
        let store = Store(initialState: state) {
            HomeAssistantFeature()
        } withDependencies: {
            fake.install(in: &$0, clock: clock)
        }
        if isKnown {
            report(registry, to: store)
            report(.replaced([lamp, pump, signal, remote, loose]), to: store)
            report(.phase(.connected), to: store)
        }
        return store
    }

    private func report(_ event: HomeAssistantUpdate.Event, to store: StoreOf<HomeAssistantFeature>) {
        store.send(.update(.init(generation: store.generation, event: event)))
    }

    private func ids(_ sections: [HomeAssistantSection]) -> Set<HomeAssistantEntityID> {
        Set(sections.flatMap(\.groups).flatMap(\.entities).map(\.id))
    }

    private func groupSelection(
        in section: Section, of store: StoreOf<HomeAssistantFeature>
    ) throws -> HomeAssistantGroupSelection {
        let listed = try #require(store.settingsSections.first { $0.kind == section })
        return store.state.selection(of: try #require(listed.groups.first { $0.deviceID == "dev" }))
    }

    // MARK: - One entity

    @Test func nothingIsSelectedAtFirst() throws {
        #expect(HomeAssistantFeature.State().selected.isEmpty)
        let store = try makeStore()
        #expect(store.tabSections.isEmpty)
        #expect(ids(store.settingsSections) == [lamp.id, pump.id, remote.id, loose.id])
        #expect(store.tabEmptyState == .noneSelected)
    }

    @Test func tickingShowsAnEntityInTheTabAndStoresIt() throws {
        let store = try makeStore()
        store.send(.entitySelectionToggled(lamp.id))
        #expect(store.selected == [lamp.id])
        #expect(ids(store.tabSections) == [lamp.id])
        #expect(store.tabEmptyState == nil)
        store.send(.entitySelectionToggled(pump.id))
        store.send(.entitySelectionToggled(lamp.id))
        #expect(ids(store.tabSections) == [pump.id])
        // Stored without waiting for an effect: quick clicks must not overtake each other.
        #expect(fake.events == [
            .selectionStored([lamp.id]), .selectionStored([lamp.id, pump.id]), .selectionStored([pump.id]),
        ])
    }

    @Test func aStoredSelectionIsShownOnceTheEntitiesAreKnown() throws {
        let store = try makeStore(selected: [lamp.id, signal.id])
        #expect(store.selected == [lamp.id, signal.id])
        #expect(ids(store.tabSections) == [lamp.id, signal.id], "Hiding does not matter in the tab")
        #expect(fake.events.isEmpty, "Reading is no change")
    }

    @Test func tickingWorksWithoutAConnection() throws {
        let store = try makeStore()
        report(.phase(.waiting(attempt: 1, .unreachable)), to: store)
        store.send(.entitySelectionToggled(lamp.id))
        store.send(.groupSelectionToggled(section: kitchen, deviceID: "dev"))
        #expect(store.selected == [lamp.id, remote.id])
        #expect(ids(store.tabSections) == [lamp.id, remote.id])
    }

    @Test func unknownEntitiesAndGroupsAreIgnored() throws {
        let store = try makeStore()
        store.send(.entitySelectionToggled(lamp.id))
        store.send(.entitySelectionToggled(try entityID("light.unknown")))
        store.send(.groupSelectionToggled(section: office, deviceID: "gone"))
        store.send(.groupSelectionToggled(section: .other, deviceID: "dev"))
        #expect(store.selected == [lamp.id])
        #expect(fake.events == [.selectionStored([lamp.id])])
    }

    // MARK: - Device groups

    @Test func aGroupGoesFromSomeToAllToNone() throws {
        let store = try makeStore(selected: [lamp.id, loose.id])
        #expect(try groupSelection(in: office, of: store) == .some)
        #expect(try groupSelection(in: kitchen, of: store) == .none)

        store.send(.groupSelectionToggled(section: office, deviceID: "dev"))
        #expect(store.selected == [lamp.id, pump.id, loose.id], "Not the hidden one, nor the one in the kitchen")
        #expect(try groupSelection(in: office, of: store) == .all)

        store.send(.groupSelectionToggled(section: office, deviceID: "dev"))
        #expect(store.selected == [loose.id])
        #expect(try groupSelection(in: office, of: store) == .none)
        #expect(ids(store.tabSections) == [loose.id])
        #expect(fake.events == [.selectionStored([lamp.id, pump.id, loose.id]), .selectionStored([loose.id])])
    }

    @Test func aGroupContainsHiddenEntitiesWhenTheyAreListed() throws {
        let store = try makeStore(showsHidden: true)
        store.send(.groupSelectionToggled(section: office, deviceID: "dev"))
        #expect(store.selected == [lamp.id, pump.id, signal.id])
    }

    @Test func aSearchLimitsAGroupToItsMatches() throws {
        let store = try makeStore(selected: [lamp.id])
        store.send(.queryChanged("pump"))
        #expect(try groupSelection(in: office, of: store) == .none, "The ticked lamp is not listed")
        store.send(.groupSelectionToggled(section: office, deviceID: "dev"))
        #expect(store.selected == [lamp.id, pump.id])
        #expect(try groupSelection(in: office, of: store) == .all)
        store.send(.groupSelectionToggled(section: office, deviceID: "dev"))
        #expect(store.selected == [lamp.id])
    }

    @Test func entitiesWithoutADeviceAreAGroup() throws {
        let store = try makeStore()
        store.send(.groupSelectionToggled(section: office, deviceID: nil))
        #expect(store.selected == [loose.id])
    }

    // MARK: - Lists

    @Test func aTickedHiddenEntityCanBeUnticked() throws {
        let store = try makeStore(selected: [signal.id])
        #expect(ids(store.settingsSections).contains(signal.id))
        store.send(.entitySelectionToggled(signal.id))
        #expect(store.selected.isEmpty)
        #expect(!ids(store.settingsSections).contains(signal.id))
        store.send(.queryChanged("signal"))
        #expect(ids(store.settingsSections) == [signal.id], "A search still finds it")
    }

    @Test func searchAndHiddenOptionDoNotTouchTheTab() throws {
        let store = try makeStore(selected: [lamp.id, signal.id])
        let isInvalidated = LockIsolated(false)
        withObservationTracking { _ = store.tabSections } onChange: { isInvalidated.setValue(true) }
        store.send(.queryChanged("pump"))
        #expect(ids(store.settingsSections) == [pump.id])
        store.send(.showsHiddenChanged(true))
        store.send(.showsHiddenChanged(false))
        #expect(ids(store.tabSections) == [lamp.id, signal.id])
        #expect(!isInvalidated.value)
    }

    @Test func theSameSearchTextDoesNotRebuildTheList() throws {
        let store = try makeStore()
        store.send(.queryChanged("pump"))
        let isInvalidated = LockIsolated(false)
        withObservationTracking { _ = store.settingsSections } onChange: { isInvalidated.setValue(true) }
        store.send(.queryChanged("pump"))
        #expect(!isInvalidated.value)
    }

    /// Sorting a large home for every batch would block the main thread four times per second.
    @Test func plainStatesRebuildNeitherList() throws {
        let store = try makeStore(selected: [lamp.id])
        try #require(ids(store.tabSections) == [lamp.id])
        let isInvalidated = LockIsolated(false)
        withObservationTracking {
            _ = (store.tabSections, store.settingsSections)
        } onChange: { isInvalidated.setValue(true) }
        var lit = lamp
        lit.state = .on
        report(.changed([lit], removed: []), to: store)
        #expect(store.home.entities[lamp.id] == lit)
        #expect(!isInvalidated.value)

        lit.name = "Another Name"
        report(.changed([lit], removed: []), to: store)
        #expect(store.tabSections.flatMap(\.groups).flatMap(\.entities).map(\.name) == ["Another Name"])
    }

    @Test func aMissingEntityStaysSelectedAndReturns() throws {
        let store = try makeStore(selected: [lamp.id, pump.id])
        report(.changed([], removed: [lamp.id]), to: store)
        #expect(ids(store.tabSections) == [pump.id])
        #expect(store.tabEmptyState == nil)
        report(.replaced([loose]), to: store)
        #expect(store.tabSections.isEmpty)
        #expect(store.tabEmptyState == .noneFound)
        #expect(store.selected == [lamp.id, pump.id])
        report(.changed([lamp], removed: []), to: store)
        #expect(ids(store.tabSections) == [lamp.id])
        #expect(fake.events.isEmpty)
    }

    @Test(arguments: [HomeAssistantPhase.idle, .loading, .waiting(attempt: 1, .unreachable), .authenticationFailed])
    func withoutAConnectionTheStatusExplainsTheEmptyTab(phase: HomeAssistantPhase) throws {
        let store = try makeStore()
        #expect(store.tabEmptyState == .noneSelected)
        report(.phase(phase), to: store)
        #expect(store.tabEmptyState == nil)
    }

    // MARK: - Server changes

    /// Another address is often the same Home Assistant, and a new token always is.
    @Test(arguments: ["ha.local", "https://other.example"])
    func anotherAddressOrTokenKeepsTheSelection(address: String) throws {
        let store = try makeStore(selected: [lamp.id])
        store.send(.settings(.delegate(.serverChanged(try server(address)))))
        #expect(store.selected == [lamp.id])
        #expect(fake.events.isEmpty)
        report(registry, to: store)
        report(.replaced([lamp, pump]), to: store)
        #expect(ids(store.tabSections) == [lamp.id])
    }

    @Test(arguments: [false, true])
    func removingTheServerClearsTheSelectionOnlyIfItSucceeds(keychainFails: Bool) async throws {
        fake.keychainFails.setValue(keychainFails)
        let store = try makeStore(selected: [lamp.id])
        store.send(.settings(.removeTapped))
        store.send(.settings(.confirmationAccepted))
        #expect(store.selected == [lamp.id], "The removal has not finished")
        await reached("The removal ends") { !store.settings.isRemoving }
        await letWorkRun(clock)
        if keychainFails {
            #expect(store.selected == [lamp.id])
            #expect(ids(store.tabSections) == [lamp.id])
            #expect(fake.events == [.tokensNotDeleted])
        } else {
            #expect(store.selected.isEmpty)
            #expect(store.tabSections.isEmpty)
            #expect(fake.events == [.tokensDeleted, .originStored(nil), .selectionStored([])])
        }
    }
}
