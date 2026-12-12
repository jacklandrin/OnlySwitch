import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteDefaultLayoutLoadingTests {
    private let mac = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000E11")!, displayName: "Mac",
                                lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private struct ReadFailure: Error {}

    @Test func dashboardNormalizesOnlySuccessfulMissingStorageAndDoesNotSaveImplicitDefaults() async {
        let defaults = RemoteDefaultControls.dashboard(macID: mac.id)
        let store = TestStore(initialState: DashboardFeature.State(pairedMacs: [mac], selectedMacID: mac.id)) { DashboardFeature() } withDependencies: {
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.loadStatuses = { _ in nil }
        }
        await store.send(.task) { $0.isActive = true; $0.selectionGeneration = 1 }
        await store.receive(.selectedDataLoaded(1, mac.id, .success(defaults, nil, []))) {
            $0.orderedSelectedIDs = defaults.order
        }
        #expect(store.state.displayDescriptors.map(\.id) == defaults.order)
        #expect(store.state.subscriptionControlIDs.isEmpty)
    }

    @Test func dashboardReadFailureDoesNotInventDefaultSelections() async {
        let store = TestStore(initialState: DashboardFeature.State(pairedMacs: [mac], selectedMacID: mac.id)) { DashboardFeature() } withDependencies: {
            $0.remotePersistence.loadLayout = { _ in throw ReadFailure() }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.loadStatuses = { _ in nil }
        }
        await store.send(.task) { $0.isActive = true; $0.selectionGeneration = 1 }
        await store.receive(.selectedDataLoaded(1, mac.id, .failure))
        #expect(store.state.orderedSelectedIDs.isEmpty)
        #expect(store.state.displayDescriptors.isEmpty)
    }

    @Test func dashboardSavedEmptyLayoutStaysEmpty() async {
        let empty = MacDashboardLayout(macID: mac.id, selectedControlIDs: [], order: [])
        let store = TestStore(initialState: DashboardFeature.State(pairedMacs: [mac], selectedMacID: mac.id)) { DashboardFeature() } withDependencies: {
            $0.remotePersistence.loadLayout = { _ in empty }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.loadStatuses = { _ in nil }
        }
        await store.send(.task) { $0.isActive = true; $0.selectionGeneration = 1 }
        await store.receive(.selectedDataLoaded(1, mac.id, .success(empty, nil, [])))
        #expect(store.state.displayDescriptors.isEmpty)
    }

    @Test func settingsUsesTheSameFourDefaultsOnlyAfterSuccessfulMissingStorage() async {
        let defaults = RemoteDefaultControls.dashboard(macID: mac.id)
        let store = TestStore(initialState: SettingsFeature.State(pairedMacs: [mac])) { SettingsFeature() } withDependencies: {
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
        }
        await store.send(.selectedMacChanged(mac.id)) { $0.selectedMacID = self.mac.id; $0.selectionGeneration = 1 }
        await store.receive(.delegate(.selectedMacChanged(mac)))
        await store.receive(.selectedMacDataLoaded(1, mac.id, defaults, nil)) {
            $0.selectedControlIDs = defaults.selectedControlIDs
            $0.order = defaults.order
        }
        #expect(store.state.pendingLayoutSaves.isEmpty)
    }

    @Test func settingsReadFailureDoesNotTreatNilFailurePayloadAsANewMac() async {
        let store = TestStore(initialState: SettingsFeature.State(pairedMacs: [mac])) { SettingsFeature() } withDependencies: {
            $0.remotePersistence.loadLayout = { _ in throw ReadFailure() }
            $0.remotePersistence.loadCatalog = { _ in nil }
        }
        await store.send(.selectedMacChanged(mac.id)) { $0.selectedMacID = self.mac.id; $0.selectionGeneration = 1 }
        await store.receive(.delegate(.selectedMacChanged(mac)))
        await store.receive(.selectedMacDataLoaded(1, mac.id, nil, nil))
        #expect(store.state.selectedControlIDs.isEmpty)
        #expect(store.state.order.isEmpty)
        #expect(store.state.pendingLayoutSaves.isEmpty)
    }

    @Test func pendingSettingsSaveWinsOverAConcurrentMissingLayoutDefault() async {
        let pending = MacDashboardLayout(macID: mac.id, selectedControlIDs: [], order: [])
        let defaults = RemoteDefaultControls.dashboard(macID: mac.id)
        var state = SettingsFeature.State(pairedMacs: [mac])
        state.pendingLayoutSaves[mac.id] = pending
        let store = TestStore(initialState: state) { SettingsFeature() } withDependencies: {
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
        }
        await store.send(.selectedMacChanged(mac.id)) { $0.selectedMacID = self.mac.id; $0.selectionGeneration = 1 }
        await store.receive(.delegate(.selectedMacChanged(mac)))
        await store.receive(.selectedMacDataLoaded(1, mac.id, defaults, nil))
        #expect(store.state.selectedControlIDs.isEmpty)
        #expect(store.state.order.isEmpty)
        #expect(store.state.pendingLayoutSaves[mac.id] == pending)
    }

    @Test func settingsSavedEmptyLayoutStaysEmpty() async {
        let empty = MacDashboardLayout(macID: mac.id, selectedControlIDs: [], order: [])
        let store = TestStore(initialState: SettingsFeature.State(pairedMacs: [mac])) { SettingsFeature() } withDependencies: {
            $0.remotePersistence.loadLayout = { _ in empty }
            $0.remotePersistence.loadCatalog = { _ in nil }
        }
        await store.send(.selectedMacChanged(mac.id)) { $0.selectedMacID = self.mac.id; $0.selectionGeneration = 1 }
        await store.receive(.delegate(.selectedMacChanged(mac)))
        await store.receive(.selectedMacDataLoaded(1, mac.id, empty, nil))
        #expect(store.state.order.isEmpty)
    }

    @Test func customizeCreatesAndSavesSixDefaultsWhenBothLayoutsAreMissing() async {
        let seed = RemoteDefaultControls.customize(macID: mac.id, catalog: nil)
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in nil }
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        await store.send(.selectedMacChanged(mac.id)) { $0.macID = self.mac.id; $0.loadGeneration = 1 }
        await store.receive(.layoutLoaded(1, mac.id, .missing(seed: seed))) { $0.layout = seed; $0.storage = .loaded }
        await store.receive(.saveFinished(macID: mac.id, succeeded: true))
        #expect(saved.value == [seed])
        #expect(store.state.modules.count == 6)
        #expect(store.state.modules.count < RemoteCustomizeFeature.freeControlLimit)
    }

    @Test func rootImportsSixNewUserDefaultsImmediatelyWhileInitialMembershipIsUnresolved() async {
        var state = withDependencies {
            $0.defaultAppStorage = UserDefaults(suiteName: "six-defaults-startup-\(UUID().uuidString)")!
        } operation: {
            RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        }
        state.selectedMacID = mac.id
        state.selectedPage = .customize
        state.isForegrounded = false
        state.customize.macID = mac.id
        state.customize.loadGeneration = 1
        let seed = RemoteDefaultControls.customize(macID: mac.id, catalog: nil)
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        store.exhaustivity = .off
        #expect(store.state.plusAccess.hasResolvedEntitlement == false)
        await store.send(.customize(.layoutLoaded(1, mac.id, .missing(seed: seed))))
        for _ in 0..<5 {
            await store.skipReceivedActions(strict: false)
            await store.finish()
        }
        await store.skipReceivedActions(strict: false)
        #expect(store.state.plusAccess.hasResolvedEntitlement == false)
        #expect(store.state.customize.storage == .loaded)
        #expect(store.state.customize.layout == seed)
        #expect(store.state.customize.modules.count == 6)
        #expect(store.state.pendingCustomizeSeed == nil)
        #expect(saved.value == [seed])
    }

    @Test func customizeDashboardReadErrorIsUnreadableAndNeverSavedAsNewDefaults() async {
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in nil }
            $0.remotePersistence.loadLayout = { _ in throw ReadFailure() }
            $0.remotePersistence.loadCatalog = { _ in nil }
        }
        await store.send(.selectedMacChanged(mac.id)) { $0.macID = self.mac.id; $0.loadGeneration = 1 }
        await store.receive(.layoutLoaded(1, mac.id, .unreadable)) {
            $0.layout = MacCustomizeLayout(macID: self.mac.id)
            $0.storage = .unreadable
        }
        #expect(store.state.canEdit == false)
    }

    @Test(arguments: [false, true])
    func missingCustomizeImportsTheSavedDashboardIncludingIntentionalEmptySelection(empty: Bool) async {
        let shortcut = RemoteControlID(kind: .shortcut, value: "saved")
        let dashboard = MacDashboardLayout(macID: mac.id, selectedControlIDs: empty ? [] : [shortcut, .darkMode],
                                           order: empty ? [] : [shortcut, .darkMode])
        let seed = MacCustomizeLayout.seeded(macID: mac.id, dashboard: dashboard, catalog: nil)
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in nil }
            $0.remotePersistence.loadLayout = { _ in dashboard }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        await store.send(.selectedMacChanged(mac.id)) { $0.macID = self.mac.id; $0.loadGeneration = 1 }
        await store.receive(.layoutLoaded(1, mac.id, .missing(seed: seed))) { $0.layout = seed; $0.storage = .loaded }
        await store.receive(.saveFinished(macID: mac.id, succeeded: true))
        #expect(saved.value == [seed])
        #expect(store.state.modules.map(\.id) == (empty ? [] : ["control.shortcut.saved", "control.builtIn.2"]))
    }

    @Test func staleDefaultSeedNeverOverwritesTheCurrentMacOrLoadGeneration() async {
        var state = RemoteCustomizeFeature.State()
        state.macID = mac.id
        state.loadGeneration = 2
        let otherMac = UUID(uuidString: "00000000-0000-0000-0000-000000000E12")!
        let store = TestStore(initialState: state) { RemoteCustomizeFeature() }
        await store.send(.layoutLoaded(1, mac.id, .missing(seed: RemoteDefaultControls.customize(macID: mac.id, catalog: nil))))
        await store.send(.layoutLoaded(2, otherMac, .missing(seed: RemoteDefaultControls.customize(macID: otherMac, catalog: nil))))
        #expect(store.state.layout == nil)
        #expect(store.state.storage == .notLoaded)
    }

    @Test func customizeSavedEmptyLayoutRemainsEmptyWithoutReadingTheDashboardOrSaving() async {
        let empty = MacCustomizeLayout(macID: mac.id)
        let store = TestStore(initialState: RemoteCustomizeFeature.State()) { RemoteCustomizeFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in empty }
        }
        await store.send(.selectedMacChanged(mac.id)) { $0.macID = self.mac.id; $0.loadGeneration = 1 }
        await store.receive(.layoutLoaded(1, mac.id, .loaded(empty))) { $0.layout = empty; $0.storage = .loaded }
    }
}
