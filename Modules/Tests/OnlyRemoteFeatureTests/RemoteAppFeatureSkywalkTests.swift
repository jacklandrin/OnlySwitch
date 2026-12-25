import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

/// The Skywalk button in the whole app: the paywall, the settings page, the selected Mac and the page it floats over.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteAppFeatureSkywalkTests {
    private typealias AppStore = TestStoreOf<RemoteAppFeature>
    private nonisolated static let active = RemoteSubscriptionEntitlement.active(expirationDate: nil)
    private nonisolated static let audio = Data([1, 0])

    private let studio = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000F01")!, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let laptop = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000F02")!, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let phone = SkywalkPhone()

    /// Connected to the studio Mac, with the older hints out of the way.
    private func makeState(
        _ access: RemoteSkywalkFeature.Access, showsButton: Bool, defaults: UserDefaults, change: (inout RemoteAppFeature.State) -> Void = { _ in }
    ) -> RemoteAppFeature.State {
        withDependencies { $0.defaultAppStorage = defaults } operation: {
            var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
            state.selectedPage = .controls
            state.pairedMacs = [studio, laptop]
            state.selectedMacID = studio.id
            state.connectedMacIDs = [studio.id]
            state.$didShowRightTabBarHint.withLock { $0 = true }
            state.plusAccess.hasResolvedEntitlement = access != .unresolved
            state.plusAccess.entitlement = access == .plus ? Self.active : .inactive
            state.skywalk.access = access
            state.skywalk.$showsButton.withLock { $0 = showsButton }
            change(&state)
            return state
        }
    }

    private func makeStore(
        _ access: RemoteSkywalkFeature.Access = .plus, showsButton: Bool = true, change: (inout RemoteAppFeature.State) -> Void = { _ in }
    ) -> AppStore {
        let defaults = UserDefaults.skywalkTest()
        let state = makeState(access, showsButton: showsButton, defaults: defaults, change: change)
        let store: AppStore = TestStore(initialState: state) {
            RemoteAppFeature()
        } withDependencies: {
            $0.defaultAppStorage = defaults
            phone.install(in: &$0)
            $0.remoteConnection.select = { _ in }
            $0.remoteConnection.setForegrounded = { _ in }
            $0.remoteConnection.requestTrackpadStatus = { _ in }
            $0.remoteConnection.sendTrackpad = { _ in }
            $0.remotePersistence.saveAppState = { _ in }
            $0.remotePersistence.loadPairedMacs = { [studio, laptop] in [studio, laptop] }
            $0.remotePersistence.loadSystemMonitorLayout = { _ in nil }
            $0.remotePersistence.loadAphroditeLibrary = { _ in nil }
            $0.remoteIdleTimer.setIdleTimerDisabled = { _ in }
            $0.remoteSubscription.currentEntitlement = { access == .plus ? Self.active : .inactive }
        }
        store.exhaustivity = .off
        return store
    }

    private func hold(_ store: AppStore) async {
        await store.send(.skywalk(.pressed))
        await store.until("the beginning") { phone.contents == [.begin] }
        phone.hears(Self.audio)
        await store.until("the audio") { phone.contents == [.begin, .audio(Self.audio)] }
        await store.settleSkywalk()
        #expect(store.state.skywalk.phase == .listening)
    }

    /// Turns the setting on as the settings page does.
    private func toggleOn(_ store: AppStore) async throws {
        await store.send(.globalSettingsButtonTapped)
        let id = try #require(store.state.path.ids.last)
        await store.send(.path(.element(id: id, action: .globalSettings(.skywalkButtonToggled(true)))))
        await store.settleSkywalk()
    }

    private func closePaywall(_ store: AppStore) async {
        await store.send(.paywall(.dismiss))
        await store.send(.skywalk(.paywallDidDismiss))
        await store.settleSkywalk()
    }

    private func close(_ store: AppStore) async {
        await store.skipReceivedActions(strict: false)
        await store.skipInFlightEffects(strict: false)
    }

    // MARK: Plus

    @Test func theSettingsToggleReachesTheFeature() async throws {
        let store = makeStore(.free, showsButton: false)
        try await toggleOn(store)
        #expect(store.state.paywall != nil && store.state.paywallFeature == .skywalkMicrophone)
        #expect(store.state.skywalk.showsButton == false && store.state.path.count == 1)
        #expect(phone.permissionRequests.value == 0 && phone.sent.value.isEmpty)
        await close(store)
    }

    enum Payment: CaseIterable {
        case purchase, restore
        @MainActor var action: RemotePaywallFeature.Action {
            let active = RemoteSubscriptionEntitlement.active(expirationDate: nil)
            return self == .purchase ? .purchaseResponse(.success(.purchased(active))) : .restoreResponse(.success(active))
        }
    }

    /// The microphone prompt waits until the paywall is off the screen.
    @Test(arguments: Payment.allCases)
    func buyingFromSettingsTurnsItOn(payment: Payment) async throws {
        let store = makeStore(.free, showsButton: false)
        try await toggleOn(store)
        await store.send(.paywall(.presented(payment.action)))
        await store.until("access") { store.state.skywalk.access == .plus }
        await store.settleSkywalk()
        #expect(phone.permissionRequests.value == 0 && store.state.skywalk.showsButton == false)
        await closePaywall(store)
        await store.until("the button") { store.state.skywalk.isButtonShown }
        #expect(phone.permissionRequests.value == 1)
        await close(store)
    }

    @Test func closingThePaywallKeepsItOff() async throws {
        let store = makeStore(.free, showsButton: false)
        try await toggleOn(store)
        await closePaywall(store)
        // Becoming a member later for another reason is not a wish for the microphone.
        await store.send(.membershipTapped)
        await store.send(.paywall(.presented(Payment.purchase.action)))
        await store.until("access") { store.state.skywalk.access == .plus }
        await closePaywall(store)
        #expect(store.state.skywalk.showsButton == false && phone.permissionRequests.value == 0)
        await close(store)
    }

    /// For example after the subscription has ended.
    @Test(arguments: RemoteSkywalkFeatureTests.Touch.allCases)
    func aPressWhileFreeOpensThePaywallOnce(touch: RemoteSkywalkFeatureTests.Touch) async {
        let store = makeStore(.free)
        await store.send(.skywalk(touch.action))
        await store.until("the paywall") { store.state.paywall != nil }
        await store.send(.paywall(.presented(.productResponse(.failure))))
        await store.send(.skywalk(touch.action))
        await store.settleSkywalk()
        // Still the same one.
        #expect(store.state.paywall?.issue == .productLoadFailed && store.state.paywallFeature == .skywalkMicrophone)
        #expect(phone.recordings.value.isEmpty && phone.sent.value.isEmpty && phone.permissionRequests.value == 0)
        await close(store)
    }

    @Test func accessIsUnresolvedUntilStoreKitAnswers() {
        var state = makeState(.unresolved, showsButton: false, defaults: .skywalkTest())
        #expect(state.skywalkAccess == .unresolved)
        state.plusAccess.entitlement = Self.active
        #expect(state.skywalkAccess == .plus)
        state.plusAccess.hasResolvedEntitlement = true
        #expect(state.skywalkAccess == .plus)
        state.plusAccess.entitlement = .inactive
        #expect(state.skywalkAccess == .free)
    }

    /// A subscriber who is quicker than StoreKit never sees a paywall.
    @Test(arguments: [true, false])
    func aToggleBeforeStoreKitAnswersIsRemembered(isSubscriber: Bool) async throws {
        let store = makeStore(.unresolved, showsButton: false)
        try await toggleOn(store)
        #expect(store.state.paywall == nil && phone.permissionRequests.value == 0)
        await store.send(.plusAccess(.entitlementResponse(0, isSubscriber ? Self.active : .inactive)))
        if isSubscriber {
            await store.until("the button") { store.state.skywalk.isButtonShown }
            #expect(store.state.paywall == nil && phone.permissionRequests.value == 1)
        } else {
            await store.until("the paywall") { store.state.paywall != nil }
            #expect(store.state.paywallFeature == .skywalkMicrophone)
            #expect(store.state.skywalk.showsButton == false && phone.permissionRequests.value == 0)
        }
        await close(store)
    }

    @Test func anExpiredSubscriptionCancelsTheRecording() async {
        let end = Date(timeIntervalSince1970: 2_000_000_000)
        let store = makeStore { $0.plusAccess.entitlement = .active(expirationDate: end) }
        await hold(store)
        await store.send(.plusAccess(.entitlementExpired(end)))
        await store.until("the cancellation") { phone.contents.last == .cancel }
        await store.until("silence") { phone.dropped.value == 1 }
        #expect(store.state.skywalk.phase == .idle && store.state.skywalk.isButtonShown && store.state.paywall == nil)
        await close(store)
    }

    // MARK: The Mac or the app goes away

    /// Nothing said to one Mac may reach another.
    @Test func switchingTheMacStopsTheRecording() async {
        let store = makeStore()
        await hold(store)
        await store.send(.macSelected(laptop.id))
        await store.until("silence") { phone.dropped.value == 1 }
        await store.settleSkywalk()
        #expect(store.state.skywalk.phase == .idle && phone.contents == [.begin, .audio(Self.audio)])
        await close(store)
    }

    @Test func goingOfflineStopsTheRecording() async {
        let store = makeStore()
        await hold(store)
        await store.send(.connectionEvent(.offline(studio.id, nil)))
        await store.until("silence") { phone.dropped.value == 1 }
        #expect(store.state.skywalk.phase == .idle && store.state.skywalk.notice == .offline)
        await close(store)
    }

    @Test func anotherMacGoingOfflineChangesNothing() async {
        let store = makeStore()
        await hold(store)
        await store.send(.connectionEvent(.offline(laptop.id, nil)))
        await store.settleSkywalk()
        #expect(store.state.skywalk.phase == .listening && phone.dropped.value == 0)
        await close(store)
    }

    @Test func leavingTheForegroundStopsTheRecording() async {
        let store = makeStore()
        await hold(store)
        await store.send(.scenePhaseChanged(false))
        await store.until("silence") { phone.dropped.value == 1 }
        await store.until("the cancellation") { phone.contents.last == .cancel }
        #expect(store.state.skywalk.phase == .idle)
        await close(store)
    }

    // MARK: Pages

    /// What can come over the button.
    enum Cover: CaseIterable { case settings, membership, controls, trackpadSettings, aphroditeTool }

    @Test(arguments: Cover.allCases)
    func aPageOrSheetOverTheButtonStopsTheRecording(cover: Cover) async throws {
        let tool = try AphroditePersonalTool(id: UUID(), title: "Counter", html: "<html><body>Counter</body></html>", updatedAt: .distantPast)
        let store = makeStore {
            guard cover == .aphroditeTool else { return }
            $0.selectedPage = .aphrodite
            $0.aphrodite.isEntitled = true
            $0.aphrodite.apps = [tool]
        }
        await hold(store)
        switch cover {
        case .settings: await store.send(.globalSettingsButtonTapped)
        case .membership: await store.send(.membershipTapped)
        case .controls: await store.send(.controlsConfigurationButtonTapped)
        case .trackpadSettings: await store.send(.trackpad(.settingsButtonTapped))
        case .aphroditeTool: await store.send(.aphrodite(.selectApp(tool.id)))
        }
        await store.until("silence") { phone.dropped.value == 1 }
        await store.until("the cancellation") { phone.contents.last == .cancel }
        #expect(store.state.skywalk.phase == .idle)
        await close(store)
    }

    /// Once the button is released, a sheet has nothing to interrupt.
    @Test func aSheetAfterSpeakingDoesNotStopTheAnswer() async {
        let store = makeStore()
        await hold(store)
        await store.send(.skywalk(.accessibilityActivated))
        await store.send(.membershipTapped)
        await store.settleSkywalk()
        await phone.clock.advance(by: RemoteSkywalkFeature.tail)
        await store.until("the end") { phone.contents.last == .end }
        #expect(store.state.skywalk.phase == .transcribing)
        await close(store)
    }

    /// The other hand may look at another tab.
    @Test func changingTheTabDoesNotStopTheRecording() async {
        let store = makeStore()
        await hold(store)
        await store.send(.pageSelected(.trackpad))
        await store.settleSkywalk()
        #expect(store.state.selectedPage == .trackpad && store.state.skywalk.phase == .listening)
        #expect(phone.dropped.value == 0 && phone.contents.contains(.cancel) == false)
        await close(store)
    }

    @Test(arguments: [RemoteAppPage.customize, .controls, .trackpad, .systemMonitor, .aphrodite])
    func statusesOfTheSelectedMacArriveOnEveryPage(page: RemoteAppPage) async throws {
        let store = makeStore { $0.selectedPage = page }
        await hold(store)
        let id = try #require(phone.sent.value.last?.utteranceID)
        await store.send(.connectionEvent(.skywalkVoice(studio.id, .init(utteranceID: id, state: .failed(.busy)))))
        await store.until("the notice") { store.state.skywalk.notice == .busy }
        #expect(store.state.skywalk.phase == .idle)
        await close(store)
    }

    @Test func statusesOfAnotherMacAreIgnored() async throws {
        let store = makeStore()
        await hold(store)
        let id = try #require(phone.sent.value.last?.utteranceID)
        await store.send(.connectionEvent(.skywalkVoice(laptop.id, .init(utteranceID: id, state: .failed(.busy)))))
        await store.settleSkywalk()
        #expect(store.state.skywalk.phase == .listening && store.state.skywalk.notice == nil)
        await close(store)
    }

    // MARK: The guide

    enum GuideObstacle: CaseIterable {
        case noSetup, noMac, offline, pageTabHint, revealedBar, editingHint, editing, seen, alreadyOn, unavailable
    }

    /// Also for people without Plus: the badge on the card tells them.
    @Test(arguments: [RemoteSkywalkFeature.Access.unresolved, .free, .plus])
    func theGuideIsShownOnce(access: RemoteSkywalkFeature.Access) async {
        let store = makeStore(access, showsButton: false)
        #expect(store.state.showsSkywalkGuide)
        await store.send(.skywalk(.guideDismissed))
        #expect(store.state.showsSkywalkGuide == false && store.state.skywalk.didSeeGuide)
        // Also after the next launch.
        let next = store.dependencies.defaultAppStorage
        let relaunched = withDependencies { $0.defaultAppStorage = next } operation: { RemoteSkywalkFeature.State() }
        #expect(relaunched.didSeeGuide)
        await close(store)
    }

    @Test(arguments: GuideObstacle.allCases)
    func theGuideWaitsItsTurn(obstacle: GuideObstacle) {
        let studio = studio
        let state = makeState(.plus, showsButton: false, defaults: .skywalkTest()) { state in
            switch obstacle {
            case .noSetup: state.hasCompletedInitialSetup = false
            case .noMac: state.selectedMacID = nil
            case .offline: state.connectedMacIDs = []
            case .pageTabHint: state.$didShowRightTabBarHint.withLock { $0 = false }
            case .revealedBar: state.isPageTabBarRevealed = true
            case .editingHint, .editing:
                state.selectedPage = .customize
                state.customize.macID = studio.id
                state.customize.layout = MacCustomizeLayout(macID: studio.id, entries: [])
                state.customize.storage = .loaded
                state.customize.isEditing = obstacle == .editing
            case .seen: state.skywalk.$didSeeGuide.withLock { $0 = true }
            case .alreadyOn: state.skywalk.$showsButton.withLock { $0 = true }
            case .unavailable: state.skywalk.isAvailable = false
            }
        }
        #expect(state.showsSkywalkGuide == false)
    }

    // MARK: Review Demo

    /// The demo shares the preferences of the real app, and there may be a real microphone.
    @Test func reviewDemoHasNoMicrophone() async throws {
        let defaults = UserDefaults.skywalkTest()
        let mac = studio
        let state = withDependencies { $0.defaultAppStorage = defaults } operation: {
            var state = ReviewDemoFeature.State()
            state.app.pairedMacs = [mac]
            state.app.selectedMacID = mac.id
            state.app.connectedMacIDs = [mac.id]
            state.app.skywalk.access = .plus
            state.app.$didShowRightTabBarHint.withLock { $0 = true }
            return state
        }
        #expect(state.app.skywalk.isAvailable == false && state.app.showsSkywalkGuide == false)
        state.app.skywalk.$showsButton.withLock { $0 = true }
        #expect(state.app.skywalk.isButtonShown == false)

        let store = TestStore(initialState: state) { ReviewDemoFeature() } withDependencies: {
            $0.defaultAppStorage = defaults
            phone.install(in: &$0)
        }
        store.exhaustivity = .off
        await store.send(.app(.skywalk(.pressed)))
        for _ in 0..<5 { await Task.megaYield() }
        #expect(phone.recordings.value.isEmpty && phone.sent.value.isEmpty && phone.permissionRequests.value == 0)

        await store.send(.app(.globalSettingsButtonTapped))
        guard case let .globalSettings(settings)? = store.state.app.path.last else {
            Issue.record("The settings are not open")
            return
        }
        #expect(settings.showsSkywalkSection == false)
        await store.skipInFlightEffects(strict: false)
    }
}
