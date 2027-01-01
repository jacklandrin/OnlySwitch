import ComposableArchitecture
import Foundation
@testable import HomeAssistant
import OnlyControl
import Testing
@testable import AppFeature

/// Entities as modules: the host of the session, the catalog and the way to the tab.
@MainActor
struct OnlyControlHomeAssistantTests {
    private static let pump = OnlyControlModuleKind.homeAssistant(entityID: "switch.pump")

    /// A visible Controls page with the given modules, as in `OnlyControlModulesLifecycleTests`.
    private func makeStore(
        placed: [String] = [], _ prepare: (inout OnlyControlModuleHostClient) -> Void = { _ in }
    ) -> TestStoreOf<OnlyControlReducer> {
        let layout = OnlyControlLayout(entries: placed.map { .init(id: $0, size: .small) })
        var state = OnlyControlReducer.State()
        state.isWindowVisible = true
        state.layout = .init(layout: layout, storage: .loaded, catalog: [
            .init(kind: Self.pump, title: "Pump", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0),
        ])
        var host = OnlyControlModuleHostClient()
        prepare(&host)
        let store = TestStore(initialState: state) { OnlyControlReducer() } withDependencies: {
            $0.onlyControlModuleHost = host
            $0.onlyControlLayout = .init(load: { .loaded(layout) })
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        return store
    }

    // MARK: - Host

    /// Switching to edit mode and back must not disconnect.
    @Test func aPlacedEntityKeepsOneHostThroughEditing() async {
        let calls = LockIsolated<[Bool]>([])
        let store = makeStore(placed: ["ha.switch.pump"]) {
            $0.setHomeAssistantActive = { active in calls.withValue { $0.append(active) } }
        }
        await store.send(.updateModuleDemand)
        await store.send(.updateModuleDemand)
        await store.send(.layout(.editTapped)); await store.skipReceivedActions()
        await store.send(.layout(.doneTapped)); await store.skipReceivedActions()
        await store.send(.hideControl); await store.skipReceivedActions()
        await store.finish()
        #expect(calls.value == [true, false])
    }

    @Test func theGalleryIsAHostWithoutAPlacedEntity() async {
        let calls = LockIsolated<[Bool]>([])
        let store = makeStore { $0.setHomeAssistantActive = { active in calls.withValue { $0.append(active) } } }
        await store.send(.updateModuleDemand)
        await store.send(.layout(.editTapped)); await store.skipReceivedActions()
        await store.send(.layout(.doneTapped)); await store.skipReceivedActions()
        await store.send(.layout(.editTapped)); await store.skipReceivedActions()
        await store.send(.hideControl); await store.skipReceivedActions()
        await store.finish()
        #expect(calls.value == [true, false, true, false])
    }

    @Test func anotherPageEndsTheHost() async {
        let calls = LockIsolated<[Bool]>([])
        let store = makeStore(placed: ["ha.switch.pump"]) {
            $0.setHomeAssistantActive = { active in calls.withValue { $0.append(active) } }
        }
        await store.send(.updateModuleDemand)
        await store.send(.selectedSectionChanged(.homeAssistant)); await store.skipReceivedActions()
        await store.finish()
        #expect(calls.value == [true, false])
    }

    // MARK: - Catalog

    @Test func eachCatalogChangeReadsTheCatalogOnce() async {
        let (changes, change) = AsyncStream.makeStream(of: Void.self)
        let requests = LockIsolated<[[String]]>([])
        let store = makeStore(placed: ["ha.switch.pump", "mixer.app.ha.light.no", "ha.light.gone"]) {
            $0.homeAssistantCatalogChanges = { changes }
            $0.catalogInput = { controls, _, entityIDs in
                requests.withValue { $0.append(entityIDs) }
                return .init(
                    controls: controls, mixer: nil, isBrightnessAvailable: false,
                    homeAssistant: [.init(entityID: "light.new", title: "New", symbolName: "lightbulb", isOffered: true)]
                )
            }
        }
        let task = await store.send(.task)
        await drainMainActor()
        #expect(requests.value.isEmpty, "Subscribing alone is no change")
        for count in 1...2 {
            change.yield()
            await waitUntil { requests.value.count == count }
        }
        await drainMainActor()
        await store.skipReceivedActions(strict: false)
        #expect(requests.value == Array(repeating: ["switch.pump", "light.gone"], count: 2))
        #expect(store.state.layout.catalog.contains { $0.id == "ha.light.new" })
        await task.cancel()
    }

    @Test func aChangedSwitchListReadsTheCatalog() async {
        let center = NotificationCenter()
        let requests = LockIsolated(0)
        let store = makeStore(placed: ["ha.switch.pump"]) {
            $0.catalogInput = { controls, _, _ in
                requests.withValue { $0 += 1 }
                return .init(controls: controls, mixer: nil, isBrightnessAvailable: false, homeAssistant: [])
            }
        }
        store.dependencies.switchNotificationCenter = center
        store.dependencies.onlyControlClient = .init(
            fetchSwitchList: { [] }, fetchShortcutsList: { [] }, fetchEvolutionList: { [] }
        )
        let task = await store.send(.task)
        await drainMainActor()
        #expect(requests.value == 0)
        center.post(name: .changeSettings, object: nil)
        await waitUntil { requests.value == 1 }
        await store.skipReceivedActions(strict: false)
        await task.cancel()
    }

    // MARK: - Tab

    @Test(arguments: [true, false])
    func detailsOpenTheTabIfItIsShown(isTabShown: Bool) async {
        let store = makeStore(placed: ["ha.switch.pump"])
        await store.send(.availableSectionsChanged(isTabShown ? [.controls, .homeAssistant] : [.controls]))
        await store.send(.layout(.moduleActivated(Self.pump)))
        await store.skipReceivedActions()
        #expect(store.state.selectedSection == (isTabShown ? .homeAssistant : .controls))
        await store.finish()
    }

    // MARK: - Items

    private func entity(
        _ id: String, _ name: String, state: HomeAssistantStateValue = .off, area: String? = nil
    ) throws -> HomeAssistantEntity {
        HomeAssistantEntity(id: try #require(HomeAssistantEntityID(id)), name: name, state: state, areaID: area)
    }

    /// A session that knows `entities`, with a server and the given ticks.
    private func session(
        _ entities: [HomeAssistantEntity], ticked: [String], phase: HomeAssistantPhase = .connected
    ) throws -> HomeAssistantFeature.State {
        var state = HomeAssistantFeature.State(
            server: try HomeAssistantServer.parse("ha.local"),
            selected: Set(ticked.compactMap { HomeAssistantEntityID($0) })
        )
        state.home.entities = Dictionary(uniqueKeysWithValues: entities.map { ($0.id, $0) })
        state.home.areas = ["a": .init(id: "a", name: "Attic"), "b": .init(id: "b", name: "Bath")]
        state.updateTabSections()
        state.phase = phase
        return state
    }

    private typealias Item = OnlyControlCatalogInput.HomeAssistantItem

    @Test func onlyTickedEntitiesAreOfferedInTheOrderOfTheTab() throws {
        let state = try session([
            entity("switch.pump", "Pump", area: "b"), entity("light.lamp", "Lamp", state: .on, area: "a"),
            entity("scene.movie", "Movie", area: "a"), entity("fan.other", "Other", area: "a"),
        ], ticked: ["switch.pump", "light.lamp", "scene.movie"])
        // A lit lamp has the same symbol: states do not rebuild the catalog.
        #expect(state.onlyControlItems(placedIDs: []) == [
            Item(entityID: "light.lamp", title: "Lamp", symbolName: "lightbulb", isOffered: true),
            Item(entityID: "scene.movie", title: "Movie", symbolName: "theatermasks", isOffered: true),
            Item(entityID: "switch.pump", title: "Pump", symbolName: "power", isOffered: true),
        ])
    }

    @Test func placedEntitiesStayWhenUntickedOrMissing() throws {
        let state = try session(
            [entity("switch.pump", "Pump"), entity("light.lamp", "Lamp")], ticked: ["switch.pump", "light.gone_lamp"]
        )
        #expect(state.onlyControlItems(placedIDs: ["light.lamp", "light.gone_lamp", "switch.pump"]) == [
            Item(entityID: "switch.pump", title: "Pump", symbolName: "power", isOffered: true),
            Item(entityID: "light.lamp", title: "Lamp", symbolName: "lightbulb", isOffered: false),
            Item(entityID: "light.gone_lamp", title: "Gone Lamp", symbolName: "lightbulb", isOffered: false),
        ])
    }

    /// Before the first connection nothing is known, and after a loss everything still is.
    @Test func offlineItemsAreWhatIsKnown() throws {
        let unknown = try session([], ticked: ["switch.pump"], phase: .connecting)
        #expect(unknown.onlyControlItems(placedIDs: ["switch.pump"]) == [
            Item(entityID: "switch.pump", title: "Pump", symbolName: "power", isOffered: false),
        ])
        let lost = try session(
            [entity("switch.pump", "Well")], ticked: ["switch.pump"], phase: .waiting(attempt: 1, .unreachable)
        )
        #expect(lost.onlyControlItems(placedIDs: []) == [
            Item(entityID: "switch.pump", title: "Well", symbolName: "power", isOffered: true),
        ])
    }

    @Test func titlesComeFromTheHomeAndNotFromOldSections() throws {
        var state = try session([entity("switch.pump", "Old")], ticked: ["switch.pump"])
        let id = try #require(HomeAssistantEntityID("switch.pump"))
        state.home.entities[id]?.name = "New"
        #expect(state.onlyControlItems(placedIDs: [])?.map(\.title) == ["New"])
    }

    /// A layout from a backup can contain anything. What cannot be used stays stored but is not shown.
    @Test func invalidAndRepeatedIDsAreSkipped() throws {
        let state = try session([], ticked: [])
        #expect(
            state.onlyControlItems(placedIDs: ["switch.pump", "Switch.Pump", "a.b.c", "switch.pump"])?.map(\.entityID)
                == ["switch.pump"]
        )
    }

    @Test func withoutAServerThereAreNoItems() {
        #expect(HomeAssistantFeature.State().onlyControlItems(placedIDs: ["switch.pump"]) == nil)
    }

    @Test func aServerWithoutTicksHasAnEmptyList() throws {
        #expect(try session([entity("switch.pump", "Pump")], ticked: []).onlyControlItems(placedIDs: []) == [])
    }
}
