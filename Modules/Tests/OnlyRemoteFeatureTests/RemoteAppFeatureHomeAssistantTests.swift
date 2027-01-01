import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

/// Home Assistant as a part of the whole app: what is asked of the Mac on which page, and what happens between Macs.
@MainActor
struct RemoteAppFeatureHomeAssistantTests {
    private let studio = PairedMac(id: RemoteHomeAssistantFeature.State.testMacID, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let laptop = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000702")!, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let spy = HomeAssistantConnectionSpy()
    private let clock = TestClock()
    private let lampID = "light.desk_lamp"

    private func appState(_ page: RemoteAppPage, placed: [String] = [], entitled: Bool = true) -> RemoteAppFeature.State {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        state.pairedMacs = [studio, laptop]
        state.selectedMacID = studio.id
        state.connectedMacIDs = [studio.id]
        state.selectedPage = page
        state.customize.isActive = true
        state.customize.macID = studio.id
        state.customize.loadGeneration = 1
        state.customize.layout = MacCustomizeLayout(macID: studio.id, entries: placed.map { .init(id: "ha.\($0)", size: .small) })
        state.customize.storage = .loaded
        state.plusAccess.entitlement = entitled ? .active(expirationDate: nil) : .inactive
        state.plusAccess.hasResolvedEntitlement = true
        state.homeAssistant.selectedMacID = studio.id
        state.homeAssistant.connectionState = .authenticated
        state.homeAssistant.isEntitled = entitled
        return state
    }

    private func live(
        _ page: RemoteAppPage, placed: [String] = [], entitled: Bool = true,
        scope: RemoteHomeAssistantScope = .all, entities: [RemoteHomeAssistantEntity] = RemoteHomeAssistantEntity.home
    ) -> RemoteAppFeature.State {
        var state = appState(page, placed: placed, entitled: entitled)
        state.homeAssistant = .live(entities, scope: scope, isEntitled: entitled)
        return state
    }

    private func makeStore(_ state: RemoteAppFeature.State, entitled: Bool = true) -> TestStoreOf<RemoteAppFeature> {
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.continuousClock = clock
            $0.remoteConnection.record(to: spy)
            $0.remoteConnection.select = { _ in }
            $0.remoteConnection.setForegrounded = { _ in }
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
            $0.remoteConnection.setSystemMonitorStreaming = { _ in }
            $0.remoteIdleTimer.setIdleTimerDisabled = { _ in }
            $0.remoteSubscription.currentEntitlement = { entitled ? .active(expirationDate: nil) : .inactive }
            $0.remotePersistence.saveAppState = { _ in }
            $0.remotePersistence.loadPairedMacs = { [studio, laptop] in [studio, laptop] }
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.loadCustomizeLayout = { _ in nil }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
            $0.remotePersistence.loadSystemMonitorLayout = { _ in nil }
            $0.remotePersistence.loadAphroditeLibrary = { _ in nil }
        }
        store.exhaustivity = .off
        return store
    }

    private func finish(_ store: TestStoreOf<RemoteAppFeature>) async {
        await store.drain()
        await store.skipInFlightEffects(strict: false)
    }

    // MARK: Scope

    @Test func onlyWhatIsVisibleIsAskedFor() {
        let feature = RemoteAppFeature()
        let placed = ["switch.coffee", lampID]
        #expect(feature.homeAssistantScope(appState(.homeAssistant)) == .all)
        #expect(feature.homeAssistantScope(appState(.homeAssistant, placed: placed)) == .all(and: placed))
        #expect(feature.homeAssistantScope(appState(.customize, placed: placed)) == .entities(placed))
        #expect(feature.homeAssistantScope(appState(.customize)) == .none)

        var gallery = appState(.customize, placed: placed)
        gallery.customize.isGalleryPresented = true
        #expect(feature.homeAssistantScope(gallery) == .all(and: placed))
        gallery.customize.layout?.entries = []
        #expect(feature.homeAssistantScope(gallery) == .all)

        for page in RemoteAppPage.allCases where page != .homeAssistant && page != .customize {
            #expect(feature.homeAssistantScope(appState(page, placed: placed)) == .none, "\(page)")
        }
        for page in [RemoteAppPage.homeAssistant, .customize] {
            var background = appState(page, placed: placed)
            background.isForegrounded = false
            #expect(feature.homeAssistantScope(background) == .none, "\(page)")
        }
    }

    @Test func aHugePageAsksForAsManyModulesAsTheMacAccepts() {
        let placed = (0..<300).map { "light.lamp_\($0)" }
        let scope = RemoteAppFeature().homeAssistantScope(appState(.customize, placed: placed))
        #expect(scope.entityIDs == Array(placed.prefix(RemoteHomeAssistantLimits.scopeIDs)))
    }

    @Test func placedIDsAreThoseOfTheModulesInTheirOrder() {
        var state = RemoteCustomizeFeature.State()
        #expect(state.placedHomeAssistantIDs.isEmpty)
        state.layout = MacCustomizeLayout(macID: studio.id, entries: [
            .init(id: "ha.switch.coffee", size: .small), .init(id: "mixer.system", size: .wide),
            .init(id: "ha.\(lampID)", size: .wide), .init(id: "ha.switch.coffee", size: .wide), .init(id: "ha.broken", size: .small),
        ])
        #expect(state.placedHomeAssistantIDs == ["switch.coffee", lampID])
    }

    // MARK: Pages

    @Test func thePageAndTheAppInFrontDecideOnTheSubscription() async {
        let store = makeStore(appState(.controls))
        await store.send(.pageSelected(.homeAssistant))
        await store.drain()
        #expect(await spy.scopes == [.all])
        await store.send(.scenePhaseChanged(false))
        await store.drain()
        #expect(await spy.scopes == [.all, .none])
        await store.send(.scenePhaseChanged(true))
        await store.drain()
        #expect(await spy.scopes == [.all, .none, .all])
        await store.send(.pageSelected(.controls))
        await store.drain()
        #expect(await spy.scopes == [.all, .none, .all, .none])
        #expect(store.state.homeAssistant.scope == .none)
        await finish(store)
    }

    /// The app starts with Customize, so nothing else may be needed for the first subscription.
    @Test func placedModulesSubscribeAsSoonAsTheLayoutIsThere() async {
        var state = appState(.customize)
        state.customize.layout = nil
        state.customize.storage = .notLoaded
        let store = makeStore(state)
        let layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "ha.\(lampID)", size: .wide)])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.drain()
        #expect(await spy.scopes == [.entities([lampID])])
        await finish(store)
    }

    @Test func theScopeFollowsCustomizeItsGalleryAndTheTab() async {
        let store = makeStore(live(.customize, placed: [lampID, "switch.coffee"], scope: .entities([lampID, "switch.coffee"])))
        await store.send(.customize(.addButtonTapped))
        await store.drain()
        await store.send(.customize(.galleryDismissed))
        await store.drain()
        await store.send(.customize(.removeTapped(id: "ha.switch.coffee")))
        await store.drain()
        await store.send(.pageSelected(.homeAssistant))
        await store.drain()
        #expect(await spy.scopes == [
            .all(and: [lampID, "switch.coffee"]), .entities([lampID, "switch.coffee"]), .entities([lampID]), .all(and: [lampID]),
        ])
        // The module keeps what it shows through all of it.
        #expect(store.state.homeAssistant.tile(for: lampID, fallbackTitle: nil).status == .ready)
        await finish(store)
    }

    @Test func aPageWithoutDevicesAsksForNothing() async {
        let store = makeStore(appState(.controls, placed: []))
        await store.send(.pageSelected(.customize))
        await store.send(.customize(.longPressRecognized))
        await store.drain()
        #expect(await spy.messages.isEmpty)
        await finish(store)
    }

    @Test func aHiddenTabStillFeedsPlacedModules() async {
        var state = appState(.controls, placed: [lampID])
        state.tabConfiguration.setVisibility(false, for: .homeAssistant)
        let store = makeStore(state)
        await store.send(.pageSelected(.homeAssistant))
        #expect(store.state.selectedPage == .controls)
        await store.send(.pageSelected(.customize))
        await store.drain()
        #expect(await spy.scopes == [.entities([lampID])])
        await finish(store)
    }

    // MARK: Gallery

    @Test func theOpenGalleryFollowsTheTickedDevices() async throws {
        let store = makeStore(appState(.customize))
        await store.send(.customize(.addButtonTapped))
        await store.drain()
        #expect(store.state.customize.catalog.items.contains { $0.kind.category == .homeAssistant } == false)
        let subscription = try #require(store.state.homeAssistant.subscription)

        func receive(_ entities: [RemoteHomeAssistantEntity], _ status: RemoteHomeAssistantSnapshot.Status = .connected) async {
            await store.send(.connectionEvent(.homeAssistant(
                studio.id, .init(subscriptionID: subscription.id, status: status, entities: entities)
            )))
            await store.drain()
        }
        await receive([.lamp, .fixture("switch.hidden", control: .toggle, isSelected: false), .plug])
        let items = store.state.customize.catalog.items.filter { $0.kind.category == .homeAssistant }
        #expect(items.map(\.id) == ["ha.light.desk_lamp", "ha.switch.coffee"])
        #expect(items.map(\.title) == ["Desk Lamp", "Coffee"])
        #expect(store.state.customize.catalog.homeAssistantNoticeKey == nil)

        // A switched lamp changes nothing that the gallery shows.
        let before = store.state.customize.catalog
        await receive([.fixture(name: "Desk Lamp", state: "off", symbol: "lightbulb.fill"), .plug])
        #expect(store.state.customize.catalog == before)

        await receive([], .notConfigured)
        #expect(store.state.customize.catalog.items.contains { $0.kind.category == .homeAssistant } == false)
        #expect(store.state.customize.catalog.homeAssistantNoticeKey == "Home Assistant is not set up")
        await finish(store)
    }

    @Test func aPlacedDeviceKeepsItsNameInTheLayout() async {
        let store = makeStore(live(.customize))
        await store.send(.customize(.addTapped(.init(
            kind: .homeAssistant(entityID: lampID), title: "Desk Lamp", icon: .systemSymbol("lightbulb")
        ))))
        await store.drain()
        #expect(store.state.customize.layout?.entries == [.init(id: "ha.light.desk_lamp", size: .wide, title: "Desk Lamp")])
        #expect(await spy.scopes.last == .entities([lampID]))
        await finish(store)
    }

    // MARK: Plus

    @Test(arguments: [
        RemoteCustomizeOperation.homeAssistantAction(entityID: "switch.coffee", .turnOn),
        .homeAssistantAction(entityID: "scene.movie", .run),
        .homeAssistantBrightnessChanged(entityID: "light.desk_lamp", percent: 60),
    ])
    func withoutPlusAModuleOpensThePaywallAndSendsNothing(operation: RemoteCustomizeOperation) async {
        let placed = [lampID, "switch.coffee", "scene.movie"]
        let store = makeStore(live(.customize, placed: placed, entitled: false, scope: .entities(placed)), entitled: false)
        await store.send(.customize(.moduleOperated(operation)))
        await store.send(.customize(.moduleOperated(.homeAssistantBrightnessCommitted(entityID: lampID))))
        await store.drain()
        #expect(store.state.paywall != nil)
        #expect(store.state.paywallFeature == .homeAssistant)
        #expect(store.state.homeAssistant.drafts.isEmpty)
        #expect(await spy.messages.isEmpty)
        await finish(store)
    }

    @Test func withPlusAModuleOperatesTheDevice() async {
        let store = makeStore(live(.customize, placed: [lampID], scope: .entities([lampID]), entities: [.lamp]))
        await store.send(.customize(.moduleOperated(.homeAssistantAction(entityID: lampID, .turnOff))))
        await store.drain()
        #expect(await spy.commands.map(\.entityID) == [lampID])
        #expect(await spy.actions == [.turnOff])
        #expect(store.state.paywall == nil)
        await finish(store)
    }

    @Test func whileArrangingAModuleDoesNothing() async {
        var state = live(.customize, placed: [lampID], scope: .entities([lampID]), entities: [.lamp])
        state.customize.isEditing = true
        let store = makeStore(state)
        await store.send(.customize(.moduleOperated(.homeAssistantAction(entityID: lampID, .turnOff))))
        await store.drain()
        #expect(await spy.messages.isEmpty)
        await finish(store)
    }

    @Test func plusEndingDuringADragReachesTheFeature() async {
        let store = makeStore(live(.homeAssistant), entitled: false)
        await store.send(.homeAssistant(.brightnessChanged(entityID: lampID, percent: 60)))
        await store.drain()
        await store.send(.plusAccess(.entitlementUpdated(.inactive)))
        await store.drain()
        #expect(store.state.homeAssistant.isEntitled == false)
        #expect(store.state.homeAssistant.drafts.isEmpty)
        await store.send(.homeAssistant(.brightnessCommitted(entityID: lampID)))
        await store.drain()
        #expect(await spy.actions == [.setBrightness(percent: 60, isFinal: false)])
        #expect(store.state.paywall == nil)
        await finish(store)
    }

    // MARK: Connection

    @Test func aResultStillArrivesAfterLeavingTheTab() async throws {
        let store = makeStore(live(.homeAssistant))
        await store.send(.homeAssistant(.actionTapped(entityID: "switch.coffee", .turnOn)))
        await store.drain()
        let command = try #require(await spy.commands.first)
        await store.send(.pageSelected(.controls))
        await store.drain()
        await store.send(.connectionEvent(.homeAssistantResult(studio.id, .init(requestID: command.requestID, failure: .rejected))))
        await store.drain()
        #expect(store.state.homeAssistant.pending.isEmpty)
        #expect(store.state.homeAssistant.failures == ["switch.coffee": .rejected])
        await finish(store)
    }

    @Test func aReconnectedMacIsAskedAgain() async {
        let store = makeStore(live(.homeAssistant))
        await store.send(.connectionEvent(.offline(studio.id, nil)))
        await store.drain()
        #expect(store.state.homeAssistant.page == .macOffline)
        #expect(store.state.homeAssistant.snapshot == nil)
        #expect(await spy.messages.isEmpty)
        await store.send(.connectionEvent(.authenticated(studio.id)))
        await store.drain()
        #expect(await spy.scopes == [.all])
        #expect(store.state.homeAssistant.page == .loading)
        await finish(store)
    }

    /// Commands carry no Mac: one that still waits would reach the next one, which may have the same lamp.
    @Test func switchingMacsForgetsTheHomeAndSendsNothingToTheNextOne() async {
        let store = makeStore(live(.homeAssistant))
        await spy.hold()
        await store.send(.homeAssistant(.actionTapped(entityID: "scene.movie", .run)))
        await store.send(.homeAssistant(.actionTapped(entityID: "switch.coffee", .turnOn)))
        await store.send(.homeAssistant(.brightnessChanged(entityID: lampID, percent: 60)))
        await store.send(.homeAssistant(.searchQueryChanged("lamp")))
        await store.drain()
        #expect(await spy.actions == [.run])

        await store.send(.macSelected(laptop.id))
        await store.drain()
        let state = store.state.homeAssistant
        #expect(state.selectedMacID == laptop.id)
        #expect(state.snapshot == nil)
        #expect(state.subscription == nil)
        #expect(state.drafts.isEmpty)
        #expect(state.pending.isEmpty)
        #expect(state.failures.isEmpty)
        #expect(state.searchQuery.isEmpty)
        #expect(state.page == .macOffline)

        await spy.release()
        await store.send(.connectionEvent(.authenticated(laptop.id)))
        await store.drain()
        await clock.advance(by: .seconds(20))
        await store.drain()
        #expect(await spy.actions == [.run])
        #expect(await spy.scopes == [.all])
        #expect(store.state.homeAssistant.failures.isEmpty)
        await finish(store)
    }

    /// A send that hangs over a lost connection must not finish in the name of the first one of the next.
    @Test func aSendOfALostConnectionDoesNotCountForTheNextOne() async {
        let store = makeStore(live(.homeAssistant))
        await spy.hold()
        await store.send(.pageSelected(.controls))
        await store.drain()
        #expect(await spy.scopes == [.none])
        // Nothing is shown, so the feature gets no events.
        await store.send(.connectionEvent(.offline(studio.id, nil)))
        await store.send(.connectionEvent(.authenticated(studio.id)))
        await store.send(.pageSelected(.homeAssistant))
        await store.drain()
        #expect(await spy.scopes == [.none, .all])
        await spy.fail(with: .init(code: .upgradeRequired, message: "old"))
        await spy.releaseFirst()
        await store.drain()
        #expect(store.state.homeAssistant.sending != nil)
        #expect(store.state.homeAssistant.isUpgradeRequired == false)
        await spy.fail(with: nil)
        await spy.release()
        await store.drain()
        #expect(store.state.homeAssistant.sending == nil)
        await finish(store)
    }

    /// Pairing connects the new Mac before it is selected, and any event until the response drops that response.
    @Test func aNewlyPairedMacIsAskedEvenIfItsAdoptionResponseIsStale() async {
        var state = live(.homeAssistant)
        // Customize, if it was open once, would ask as well.
        state.customize = .init()
        let store = makeStore(state)
        store.dependencies.remoteConnection.adoptPairedMac = { [clock] _ in
            try? await clock.sleep(for: .seconds(1))
            return .authenticated
        }
        await store.send(.connectionEvent(.sessionStarted(laptop.id, UUID())))
        await store.send(.connectionEvent(.authenticated(laptop.id)))
        await store.drain()
        #expect(await spy.messages.isEmpty)
        await store.send(.path(.push(id: 0, state: .globalSettings(.init(tabConfiguration: .init())))))
        await store.send(.path(.element(id: 0, action: .globalSettings(.delegate(.paired(laptop))))))
        await store.drain()
        await store.send(.connectionEvent(.catalogInvalidated(laptop.id, 1)))
        await clock.advance(by: .seconds(1))
        await store.drain()
        #expect(await spy.scopes == [.all])
        #expect(store.state.homeAssistant.selectedMacID == laptop.id)
        await finish(store)
    }

    @Test func theModulesOfAnotherMacAreNotAskedFor() {
        var state = appState(.customize, placed: [lampID])
        state.selectedMacID = laptop.id
        #expect(RemoteAppFeature().homeAssistantScope(state) == .none)
        state.selectedPage = .homeAssistant
        #expect(RemoteAppFeature().homeAssistantScope(state) == .all)
    }
}
