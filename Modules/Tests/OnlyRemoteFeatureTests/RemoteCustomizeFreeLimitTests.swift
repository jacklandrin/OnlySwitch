import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteCustomizeFreeLimitTests {
    private let mac = UUID(uuidString: "00000000-0000-0000-0000-000000000C01")!

    private func item(_ number: Int) -> RemoteCustomizeCatalogItem {
        .init(kind: .control(.init(kind: .shortcut, value: "control-\(number)")), title: "Control \(number)", icon: .systemSymbol("command"))
    }

    private func entries(_ count: Int) -> [MacCustomizeLayout.Entry] {
        (0..<count).map { .init(id: item($0).id, size: .small, title: item($0).title) }
    }

    private func loaded(_ entries: [MacCustomizeLayout.Entry], entitled: Bool = false) -> RemoteCustomizeFeature.State {
        var state = RemoteCustomizeFeature.State()
        state.macID = mac
        state.layout = MacCustomizeLayout(macID: mac, entries: entries)
        state.storage = .loaded
        state.loadGeneration = 1
        state.isEntitled = entitled
        return state
    }

    @Test func freeTwelfthAdditionSavesButThirteenthRequestsPlusWithoutSaving() async {
        #expect(RemoteCustomizeFeature.freeControlLimit == 12)
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: loaded(entries(11))) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        await store.send(.addTapped(item(11))) { $0.layout?.entries = self.entries(12) }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        await store.send(.addTapped(item(12)))
        await store.receive(.delegate(.plusRequired(macID: mac)))
        #expect(saved.value.map(\.entries) == [entries(12)])
        #expect(store.state.layout?.entries == entries(12))
    }

    @Test func plusCanAddBeyondTwelve() async {
        let store = TestStore(initialState: loaded(entries(12), entitled: true)) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        await store.send(.addTapped(item(12))) { $0.layout?.entries = self.entries(13) }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
    }

    @Test func duplicateAtQuotaDoesNotAskForPlusOrSave() async {
        let store = TestStore(initialState: loaded(entries(12))) { RemoteCustomizeFeature() }
        await store.send(.addTapped(item(3)))
    }

    @Test func rapidDistinctAddsReserveTheTwelfthSlotAtomically() async {
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: loaded(entries(11))) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        store.exhaustivity = .off
        await store.send(.addTapped(item(11)))
        await store.send(.addTapped(item(12)))
        await store.receive(.delegate(.plusRequired(macID: mac)))
        await store.skipReceivedActions(strict: false)
        await store.finish()
        #expect(store.state.layout?.entries == entries(12))
        #expect(saved.value.map(\.entries) == [entries(12)])
    }

    @Test func removingAModuleMakesRoomForAnother() async {
        let store = TestStore(initialState: loaded(entries(12))) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        await store.send(.removeTapped(id: item(4).id)) { $0.layout?.entries.remove(at: 4) }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        await store.send(.addTapped(item(12))) { $0.layout?.entries.append(self.entries(13)[12]) }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(store.state.modules.count == 12)
    }

    @Test func allSourcesAndMissingPlaceholdersCountButUnknownAndDuplicateEntriesDoNot() async {
        let kinds: [RemoteCustomizeModuleKind] = [
            .control(.darkMode), .control(.init(kind: .evolution, value: "missing")),
            .control(.init(kind: .shortcut, value: "missing")), .systemVolume,
            .appVolume(appID: "not.running"), .brightness(displayID: 999), .menuBarSpacing, .systemStatus(.cpu), .agentUsage(.codex),
            .homeAssistant(entityID: "light.missing"),
        ]
        let mixed = kinds.map { MacCustomizeLayout.Entry(id: $0.persistentID, size: $0.defaultSize) }
            + entries(1) + [.init(id: "future.widget", size: .small), .init(id: "mixer.system", size: .wide)]
        let store = TestStore(initialState: loaded(mixed)) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        #expect(store.state.modules.count == 11)
        #expect(store.state.catalog.items.isEmpty)
        await store.send(.addTapped(item(11))) { $0.layout?.entries.append(self.entries(12)[11]) }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        await store.send(.addTapped(item(12)))
        await store.receive(.delegate(.plusRequired(macID: mac)))
        #expect(store.state.modules.count == 12)
        #expect(store.state.layout?.entries.count == 14)
    }

    @Test func invalidLayoutsNeverSaveOrAskForPlus() async {
        var unreadable = loaded(entries(12))
        unreadable.storage = .unreadable
        var noLayout = loaded(entries(12))
        noLayout.layout = nil
        for state in [RemoteCustomizeFeature.State(), unreadable, noLayout] {
            let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
            await store.send(.addTapped(item(12)))
        }
    }

    @Test(arguments: [false, true])
    func newSeedCapsOnlyFreeRenderedUniqueModules(entitled: Bool) async {
        let seedEntries = [MacCustomizeLayout.Entry(id: "future.widget", size: .small)]
            + entries(2) + [.init(id: item(0).id, size: .wide)] + Array(entries(15).dropFirst(2))
        let seed = MacCustomizeLayout(macID: mac, entries: seedEntries)
        var state = loaded([], entitled: entitled)
        state.layout = nil
        state.storage = .notLoaded
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        let expected = entitled ? seed : MacCustomizeLayout(macID: mac, entries: entries(12))
        await store.send(.layoutLoaded(1, mac, .missing(seed: seed))) {
            $0.layout = expected
            $0.storage = .loaded
        }
        await store.receive(.saveFinished(macID: mac, succeeded: true))
        #expect(saved.value == [expected])
    }

    @Test func existingOversizedLayoutLoadsWithoutTrimmingOrSaving() async {
        var state = loaded([])
        state.layout = nil
        state.storage = .notLoaded
        let existing = MacCustomizeLayout(macID: mac, entries: entries(15) + [.init(id: "future.widget", size: .wide)])
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
        await store.send(.layoutLoaded(1, mac, .loaded(existing))) {
            $0.layout = existing
            $0.storage = .loaded
        }
        await store.send(.addTapped(item(16)))
        await store.receive(.delegate(.plusRequired(macID: mac)))
        #expect(store.state.layout == existing)
    }
}
