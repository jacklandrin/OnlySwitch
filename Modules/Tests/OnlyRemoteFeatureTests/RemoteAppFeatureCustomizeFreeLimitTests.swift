import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteAppFeatureCustomizeFreeLimitTests {
    private let mac = UUID(uuidString: "00000000-0000-0000-0000-000000000D01")!
    private let other = UUID(uuidString: "00000000-0000-0000-0000-000000000D02")!

    private func item(_ number: Int) -> RemoteCustomizeCatalogItem {
        .init(kind: .control(.init(kind: .shortcut, value: "control-\(number)")), title: "Control \(number)", icon: .systemSymbol("command"))
    }

    private func state(count: Int = 12, entitled: Bool = false, gallery: Bool = false, bypass: Bool = false) -> RemoteAppFeature.State {
        withDependencies {
            $0.defaultAppStorage = UserDefaults(suiteName: "customize-limit-\(UUID().uuidString)")!
        } operation: {
            var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
            state.selectedPage = .customize
            state.selectedMacID = mac
            state.isForegrounded = false   // No live network streams are needed for placement tests.
            state.customize.macID = mac
            state.customize.storage = .loaded
            state.customize.isEditing = true
            state.customize.isGalleryPresented = gallery
            state.customize.layout = MacCustomizeLayout(macID: mac, entries: (0..<count).map {
                .init(id: item($0).id, size: .small, title: item($0).title)
            })
            state.plusAccess.entitlement = entitled ? .active(expirationDate: nil) : .inactive
            #if DEBUG
            state.plusAccess.$bypassPlusPaywall.withLock { $0 = bypass }
            #endif
            return state
        }
    }

    @Test(arguments: [false, true])
    func authoritativeAccessOverridesTheChildsStaleBitBeforeAdding(entitled: Bool) async {
        var state = state(entitled: entitled)
        state.customize.isEntitled = entitled == false
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        store.exhaustivity = .off
        await store.send(.customize(.addTapped(item(12))))
        await store.settleLimitActions()
        #expect(store.state.customize.isEntitled == entitled)
        #expect(store.state.customize.modules.count == (entitled ? 13 : 12))
        #expect(saved.value.count == (entitled ? 1 : 0))
        #expect((store.state.paywall != nil) == (entitled == false))
        if entitled == false { #expect(store.state.paywallFeature == .customizeControls) }
    }

    @Test func blockedGalleryAddWaitsForActualDismissalThenShowsTheExplanatoryPaywall() async {
        var state = state(gallery: true)
        state.customize.searchQuery = "new"
        let store = TestStore(initialState: state) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customize(.addTapped(item(12))))
        await store.settleLimitActions()
        #expect(store.state.customize.modules.count == 12)
        #expect(store.state.customize.isGalleryPresented == false)
        #expect(store.state.customize.isEditing)
        #expect(store.state.customize.searchQuery.isEmpty)
        #expect(store.state.pendingCustomizePaywallMacID == mac)
        #expect(store.state.paywall == nil)
        // A second queued denial must not mistake the closing sheet for an already-dismissed sheet.
        await store.send(.customize(.delegate(.plusRequired(macID: mac))))
        await store.settleLimitActions()
        #expect(store.state.pendingCustomizePaywallMacID == mac)
        #expect(store.state.paywall == nil)
        await store.send(.customizeGalleryDidDismiss)
        await store.settleLimitActions()
        #expect(store.state.pendingCustomizePaywallMacID == nil)
        #expect(store.state.paywallFeature == .customizeControls)
        #expect(store.state.paywall != nil)
        let paywall = store.state.paywall
        await store.send(.customizeGalleryDidDismiss)
        #expect(store.state.paywall == paywall)
        #expect(RemotePlusFeature.customizeControls.symbol == "square.grid.2x2")
    }

    @Test func ordinaryGalleryDismissalDoesNotOpenAPaywall() async {
        let store = TestStore(initialState: state(gallery: true)) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customize(.galleryDismissed))
        await store.send(.customizeGalleryDidDismiss)
        await store.settleLimitActions()
        #expect(store.state.paywall == nil)
        #expect(store.state.pendingCustomizePaywallMacID == nil)
    }

    @Test func delayedQuotaDelegateForAnotherMacDoesNotBlockTheCurrentMacEvenAtQuota() async {
        var state = state(gallery: true)
        state.selectedMacID = other
        state.customize.macID = other
        state.customize.layout = MacCustomizeLayout(macID: other, entries: state.customize.layout?.entries ?? [])
        let store = TestStore(initialState: state) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customize(.delegate(.plusRequired(macID: mac))))
        await store.settleLimitActions()
        #expect(store.state.customize.modules.count == 12)
        #expect(store.state.customize.isGalleryPresented)
        #expect(store.state.pendingCustomizePaywallMacID == nil)
        #expect(store.state.paywall == nil)
    }

    @Test(arguments: ["different-mac", "different-page", "now-plus"])
    func pendingPaywallIsDiscardedWhenItsSourceContextIsNoLongerCurrent(change: String) async {
        var state = state()
        state.pendingCustomizePaywallMacID = mac
        switch change {
        case "different-mac": state.selectedMacID = other
        case "different-page": state.selectedPage = .controls
        default: state.plusAccess.entitlement = .active(expirationDate: nil)
        }
        let store = TestStore(initialState: state) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customizeGalleryDidDismiss)
        await store.settleLimitActions()
        #expect(store.state.pendingCustomizePaywallMacID == nil)
        #expect(store.state.paywall == nil)
    }

    @Test(arguments: ["reopened-gallery", "now-below-quota"])
    func obsoleteDismissalCallbackDoesNotOpenTheQuotaPaywall(change: String) async {
        var state = state(count: change == "now-below-quota" ? 11 : 12, gallery: change == "reopened-gallery")
        state.pendingCustomizePaywallMacID = mac
        let store = TestStore(initialState: state) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customizeGalleryDidDismiss)
        await store.settleLimitActions()
        #expect(store.state.pendingCustomizePaywallMacID == nil)
        #expect(store.state.paywall == nil)
        #expect(store.state.customize.isGalleryPresented == (change == "reopened-gallery"))
    }

    @Test(arguments: [false, true])
    func firstSeedWaitsForAnAcceptedEntitlementResultBeforeChoosingTheFreeCap(entitled: Bool) async throws {
        var initial = state(count: 0)
        initial.customize.layout = nil
        initial.customize.storage = .notLoaded
        initial.customize.loadGeneration = 1
        initial.plusAccess.refreshGeneration = 1
        #expect(initial.plusAccess.hasResolvedEntitlement == false)
        let seed = try #require(state(count: 15).customize.layout)
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: initial) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        store.exhaustivity = .off
        await store.send(.customize(.layoutLoaded(1, mac, .missing(seed: seed))))
        await store.settleLimitActions()
        #expect(store.state.customize.layout == nil)
        #expect(store.state.customize.storage == .notLoaded)
        #expect(saved.value.isEmpty)

        // A superseded response does not resolve membership or release the waiting seed.
        await store.send(.plusAccess(.entitlementResponse(0, .inactive)))
        await store.settleLimitActions()
        #expect(store.state.plusAccess.hasResolvedEntitlement == false)
        #expect(store.state.customize.layout == nil)
        #expect(saved.value.isEmpty)

        await store.send(.plusAccess(.entitlementResponse(1, entitled ? .active(expirationDate: nil) : .inactive)))
        await store.settleLimitActions()
        let expected = Array(seed.entries.prefix(entitled ? 15 : 12))
        #expect(store.state.plusAccess.hasResolvedEntitlement)
        #expect(store.state.customize.storage == .loaded)
        #expect(store.state.customize.layout?.entries == expected)
        #expect(saved.value.map(\.entries) == [expected])
        #expect(store.state.pendingCustomizeSeed == nil)
    }

    @Test func existingSavedLayoutNeverWaitsForTheInitialEntitlementCheck() async throws {
        var initial = state(count: 0)
        initial.customize.layout = nil
        initial.customize.storage = .notLoaded
        initial.customize.loadGeneration = 1
        let existing = try #require(state(count: 15).customize.layout)
        let store = TestStore(initialState: initial) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.customize(.layoutLoaded(1, mac, .loaded(existing))))
        await store.settleLimitActions()
        #expect(store.state.plusAccess.hasResolvedEntitlement == false)
        #expect(store.state.customize.layout == existing)
        #expect(store.state.customize.storage == .loaded)
        #expect(store.state.pendingCustomizeSeed == nil)
    }

    @Test(arguments: ["selected-mac", "child-mac", "load-generation"])
    func deferredSeedIsDiscardedWhenItsLoadContextHasChanged(change: String) async throws {
        var initial = state(count: 0)
        initial.customize.layout = nil
        initial.customize.storage = .notLoaded
        initial.customize.loadGeneration = 1
        let seed = try #require(state(count: 15).customize.layout)
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let waiting = TestStore(initialState: initial) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        waiting.exhaustivity = .off
        await waiting.send(.customize(.layoutLoaded(1, mac, .missing(seed: seed))))
        await waiting.settleLimitActions()
        #expect(waiting.state.pendingCustomizeSeed != nil)
        #expect(saved.value.isEmpty)

        // Isolate each context guard from unrelated connection/selection effects.
        var changed = waiting.state
        switch change {
        case "selected-mac": changed.selectedMacID = other
        case "child-mac": changed.customize.macID = other
        default: changed.customize.loadGeneration = 2
        }
        let store = TestStore(initialState: changed) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        store.exhaustivity = .off
        await store.send(.plusAccess(.entitlementUpdated(.active(expirationDate: nil))))
        await store.settleLimitActions()
        #expect(store.state.pendingCustomizeSeed == nil)
        #expect(store.state.customize.layout == nil)
        #expect(store.state.customize.storage == .notLoaded)
        #expect(saved.value.isEmpty)
    }

    @Test(arguments: [false, true])
    func purchaseAndRestoreUpdatePlacementAccessWithoutAutomaticallyAddingTheBlockedControl(restore: Bool) async {
        var state = state()
        state.paywall = .init()
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        store.exhaustivity = .off
        if restore {
            await store.send(.paywall(.presented(.restoreResponse(.success(.active(expirationDate: nil))))))
        } else {
            await store.send(.paywall(.presented(.purchaseResponse(.success(.purchased(.active(expirationDate: nil)))))))
        }
        await store.settleLimitActions()
        #expect(store.state.customize.isEntitled)
        #expect(store.state.customize.modules.count == 12)
        #expect(saved.value.isEmpty)
        await store.send(.customize(.addTapped(item(12))))
        await store.settleLimitActions()
        #expect(store.state.customize.modules.count == 13)
        #expect(saved.value.count == 1)
    }

    @Test func expirationPreservesAnOversizedLayoutButBlocksTheNextAddition() async {
        let expiration = Date(timeIntervalSince1970: 2_000_000_000)
        var state = state(count: 15, entitled: true)
        state.plusAccess.entitlement = .active(expirationDate: expiration)
        state.customize.isEntitled = true
        let original = state.customize.layout
        let store = TestStore(initialState: state) { RemoteAppFeature() }
        store.exhaustivity = .off
        await store.send(.plusAccess(.entitlementExpired(expiration)))
        await store.settleLimitActions()
        #expect(store.state.customize.isEntitled == false)
        #expect(store.state.customize.layout == original)
        await store.send(.customize(.addTapped(item(15))))
        await store.settleLimitActions()
        #expect(store.state.customize.layout == original)
        #expect(store.state.paywallFeature == .customizeControls)
        #expect(store.state.paywall != nil)
    }

    #if DEBUG
    @Test func debugBypassDoesNotWaitForAnInitialEntitlementResponseToImportTheFullSeed() async throws {
        var initial = state(count: 0, bypass: true)
        initial.customize.layout = nil
        initial.customize.storage = .notLoaded
        initial.customize.loadGeneration = 1
        let seed = try #require(state(count: 15).customize.layout)
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: initial) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        store.exhaustivity = .off
        await store.send(.customize(.layoutLoaded(1, mac, .missing(seed: seed))))
        await store.settleLimitActions()
        #expect(store.state.plusAccess.hasResolvedEntitlement == false)
        #expect(store.state.customize.layout == seed)
        #expect(saved.value == [seed])
        #expect(store.state.pendingCustomizeSeed == nil)
    }

    @Test(arguments: [false, true])
    func debugBypassUsesIsolatedPreferencesAndTheSameAuthoritativeAccessRule(bypass: Bool) async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: state(bypass: bypass)) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in saved.withValue { $0 += 1 } }
        }
        store.exhaustivity = .off
        await store.send(.customize(.addTapped(item(12))))
        await store.settleLimitActions()
        #expect(store.state.customize.isEntitled == bypass)
        #expect(store.state.customize.modules.count == (bypass ? 13 : 12))
        #expect(saved.value == (bypass ? 1 : 0))
    }
    #endif
}

private extension TestStore {
    func settleLimitActions() async {
        for _ in 0..<5 {
            await skipReceivedActions(strict: false)
            await finish()
        }
        await skipReceivedActions(strict: false)
    }
}
