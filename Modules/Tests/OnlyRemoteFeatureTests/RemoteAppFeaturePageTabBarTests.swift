import ComposableArchitecture
import Foundation
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteAppFeaturePageTabBarTests {
    /// Each test gets its own throwaway defaults suite so the one-time hint flag never leaks.
    private let defaults = UserDefaults(suiteName: "page-tab-bar-tests-\(UUID().uuidString)")!

    private func makeState(
        hasCompletedInitialSetup: Bool = true,
        tabConfiguration: RemoteTabConfiguration = .init(),
        selectedPage: RemoteAppPage = .controls
    ) -> RemoteAppFeature.State {
        withDependencies {
            $0.defaultAppStorage = defaults
        } operation: {
            var state = RemoteAppFeature.State(
                hasCompletedInitialSetup: hasCompletedInitialSetup,
                tabConfiguration: tabConfiguration
            )
            state.selectedPage = selectedPage
            return state
        }
    }

    private func makeStore(
        _ state: RemoteAppFeature.State,
        clock: TestClock<Duration> = TestClock()
    ) -> TestStoreOf<RemoteAppFeature> {
        TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.defaultAppStorage = defaults
            $0.continuousClock = clock
            $0.remoteSubscription.currentEntitlement = { .inactive }
            $0.remoteConnection.setSystemMonitorStreaming = { _ in }
            $0.remoteConnection.setMenuBarSpacingStreaming = { _ in }
        }
    }

    @Test func hintShowsAfterSetupUntilFirstReveal() {
        let state = makeState()
        #expect(state.didShowRightTabBarHint == false)
        #expect(state.showsPageTabBarHint)
    }

    @Test func hintHiddenBeforeInitialSetup() {
        let state = makeState(hasCompletedInitialSetup: false)
        #expect(state.showsPageTabBarHint == false)
    }

    @Test func revealingTabBarMarksHintShown() async {
        let store = makeStore(makeState())
        await store.send(.pageTabBarRevealChanged(true)) {
            $0.isPageTabBarRevealed = true
            $0.$didShowRightTabBarHint.withLock { $0 = true }
        }
        #expect(store.state.showsPageTabBarHint == false)
        #expect(defaults.bool(forKey: "onlyremoteDidShowRightTabBarHint"))

        await store.send(.pageTabBarRevealChanged(false)) {
            $0.isPageTabBarRevealed = false
        }
        #expect(store.state.showsPageTabBarHint == false)
    }

    @Test func hidingTabBarDoesNotMarkHintShown() async {
        var state = makeState()
        state.isPageTabBarRevealed = true
        let store = makeStore(state)
        await store.send(.pageTabBarRevealChanged(false)) {
            $0.isPageTabBarRevealed = false
        }
        #expect(store.state.didShowRightTabBarHint == false)
        #expect(store.state.showsPageTabBarHint)
    }

    @Test func dismissingHintMarksItShown() async {
        let store = makeStore(makeState())
        await store.send(.pageTabBarHintDismissed) {
            $0.$didShowRightTabBarHint.withLock { $0 = true }
        }
        #expect(store.state.showsPageTabBarHint == false)
        #expect(store.state.isPageTabBarRevealed == false)
    }

    @Test func tappingLaterItemKeepsBarOpenAndSelectsForward() async {
        var state = makeState(selectedPage: .controls)
        state.isPageTabBarRevealed = true
        let store = makeStore(state)
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.pageTabBarItemTapped(.claudeUsage)) {
            $0.selectedPage = .claudeUsage
            $0.pageTransitionDirection = .forward
        }
        #expect(store.state.isPageTabBarRevealed)
        await store.skipReceivedActions()
    }

    @Test func tappingEarlierItemKeepsBarOpenAndSelectsBackward() async {
        var state = makeState(selectedPage: .claudeUsage)
        state.isPageTabBarRevealed = true
        let store = makeStore(state)
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.pageTabBarItemTapped(.controls)) {
            $0.selectedPage = .controls
            $0.pageTransitionDirection = .backward
        }
        #expect(store.state.isPageTabBarRevealed)
        await store.skipReceivedActions()
    }

    @Test func tappingSelectedItemChangesNothing() async {
        var state = makeState(selectedPage: .controls)
        state.isPageTabBarRevealed = true
        state.pageTransitionDirection = .backward
        let store = makeStore(state)
        await store.send(.pageTabBarItemTapped(.controls))
        #expect(store.state.isPageTabBarRevealed)
    }

    @Test func tappingHiddenPageKeepsSelection() async {
        var configuration = RemoteTabConfiguration()
        configuration.setVisibility(false, for: .trackpad)
        var state = makeState(tabConfiguration: configuration, selectedPage: .controls)
        state.isPageTabBarRevealed = true
        let store = makeStore(state)
        await store.send(.pageTabBarItemTapped(.trackpad))
        #expect(store.state.selectedPage == .controls)
        #expect(store.state.isPageTabBarRevealed)
    }

    @Test(arguments: [
        (from: RemoteAppPage.controls, to: RemoteAppPage.codexUsage, expected: RemotePageTransitionDirection.forward),
        (from: .codexUsage, to: .controls, expected: .backward),
        (from: .brightness, to: .menuBarSpacing, expected: .forward),
        (from: .screenshots, to: .menuBarSpacing, expected: .backward),
    ])
    func pageSelectedSetsTransitionDirection(
        from: RemoteAppPage,
        to: RemoteAppPage,
        expected: RemotePageTransitionDirection
    ) async {
        var state = makeState(selectedPage: from)
        state.pageTransitionDirection = expected == .forward ? .backward : .forward
        let store = makeStore(state)
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.pageSelected(to)) {
            $0.selectedPage = to
            $0.pageTransitionDirection = expected
        }
        await store.skipReceivedActions()
        #expect(store.state.isPageTabBarRevealed == false)
    }

    @Test func pageSelectedUsesVisibleOrderWhenPagesHidden() async {
        var configuration = RemoteTabConfiguration()
        configuration.setVisibility(false, for: .trackpad)
        let store = makeStore(makeState(tabConfiguration: configuration, selectedPage: .codexUsage))
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(.pageSelected(.systemMonitor)) {
            $0.selectedPage = .systemMonitor
            $0.pageTransitionDirection = .backward
        }
        await store.skipReceivedActions()
    }

    // MARK: Auto-hide after a vertical scrub

    private func revealedStore(clock: TestClock<Duration>) -> TestStoreOf<RemoteAppFeature> {
        var state = makeState()
        state.isPageTabBarRevealed = true
        return makeStore(state, clock: clock)
    }

    @Test func scrubEndHidesBarAfterThreeSeconds() async {
        let clock = TestClock()
        let store = revealedStore(clock: clock)
        await store.send(.pageTabBarScrubEnded)
        await clock.advance(by: .milliseconds(2_900))
        #expect(store.state.isPageTabBarRevealed)
        await clock.advance(by: .milliseconds(100))
        await store.receive(\.pageTabBarRevealChanged) {
            $0.isPageTabBarRevealed = false
        }
    }

    @Test func newScrubCancelsPendingAutoHide() async {
        let clock = TestClock()
        let store = revealedStore(clock: clock)
        await store.send(.pageTabBarScrubEnded)
        await clock.advance(by: .seconds(2))
        await store.send(.pageTabBarScrubBegan)
        await clock.advance(by: .seconds(5))
        #expect(store.state.isPageTabBarRevealed)
    }

    @Test func secondScrubEndRestartsTheDelay() async {
        let clock = TestClock()
        let store = revealedStore(clock: clock)
        await store.send(.pageTabBarScrubEnded)
        await clock.advance(by: .seconds(2))
        await store.send(.pageTabBarScrubEnded)
        await clock.advance(by: .seconds(2))
        #expect(store.state.isPageTabBarRevealed)
        await clock.advance(by: .seconds(1))
        await store.receive(\.pageTabBarRevealChanged) {
            $0.isPageTabBarRevealed = false
        }
    }

    @Test func tappingAnItemCancelsPendingAutoHide() async {
        let clock = TestClock()
        let store = revealedStore(clock: clock)
        await store.send(.pageTabBarScrubEnded)
        await store.send(.pageTabBarItemTapped(.controls))
        await clock.advance(by: .seconds(5))
        #expect(store.state.isPageTabBarRevealed)
    }

    @Test func manualHideCancelsPendingAutoHide() async {
        let clock = TestClock()
        let store = revealedStore(clock: clock)
        await store.send(.pageTabBarScrubEnded)
        await store.send(.pageTabBarRevealChanged(false)) {
            $0.isPageTabBarRevealed = false
        }
        await clock.advance(by: .seconds(5))
    }

    @Test func scrubEndWhileHiddenDoesNothing() async {
        let clock = TestClock()
        let store = makeStore(makeState(), clock: clock)
        await store.send(.pageTabBarScrubEnded)
        await clock.advance(by: .seconds(5))
    }

    // MARK: iPad pointer hover

    @Test func edgeHoverRevealsBarAndHidesItAfterDelayWithoutBarHover() async {
        let clock = TestClock()
        let store = makeStore(makeState(), clock: clock)
        await store.send(.pageTabBarEdgeHovered) {
            $0.isPageTabBarRevealed = true
            $0.$didShowRightTabBarHint.withLock { $0 = true }
        }
        await clock.advance(by: .seconds(3))
        await store.receive(\.pageTabBarRevealChanged) {
            $0.isPageTabBarRevealed = false
        }
    }

    @Test func pointerOnBarKeepsItOpenAndLeavingHidesAfterDelay() async {
        let clock = TestClock()
        let store = makeStore(makeState(), clock: clock)
        await store.send(.pageTabBarEdgeHovered) {
            $0.isPageTabBarRevealed = true
            $0.$didShowRightTabBarHint.withLock { $0 = true }
        }
        await store.send(.pageTabBarPointerHoverChanged(true)) {
            $0.isPointerOverPageTabBar = true
        }
        await clock.advance(by: .seconds(10))
        #expect(store.state.isPageTabBarRevealed)
        await store.send(.pageTabBarPointerHoverChanged(false)) {
            $0.isPointerOverPageTabBar = false
        }
        await clock.advance(by: .milliseconds(2_999))
        #expect(store.state.isPageTabBarRevealed)
        await clock.advance(by: .milliseconds(1))
        await store.receive(\.pageTabBarRevealChanged) {
            $0.isPageTabBarRevealed = false
        }
    }

    @Test func pointerReturningToBarCancelsPendingHide() async {
        let clock = TestClock()
        var state = makeState()
        state.isPageTabBarRevealed = true
        let store = makeStore(state, clock: clock)
        await store.send(.pageTabBarPointerHoverChanged(false))
        await clock.advance(by: .seconds(2))
        await store.send(.pageTabBarPointerHoverChanged(true)) {
            $0.isPointerOverPageTabBar = true
        }
        await clock.advance(by: .seconds(5))
        #expect(store.state.isPageTabBarRevealed)
    }

    @Test func scrubEndWithPointerOnBarDoesNotAutoHide() async {
        let clock = TestClock()
        var state = makeState()
        state.isPageTabBarRevealed = true
        state.isPointerOverPageTabBar = true
        let store = makeStore(state, clock: clock)
        await store.send(.pageTabBarScrubEnded)
        await clock.advance(by: .seconds(5))
        #expect(store.state.isPageTabBarRevealed)
    }

    @Test func edgeHoverWhileRevealedDoesNothing() async {
        var state = makeState()
        state.isPageTabBarRevealed = true
        let store = makeStore(state)
        await store.send(.pageTabBarEdgeHovered)
    }

    @Test func barHoverWhileHiddenIsIgnored() async {
        let store = makeStore(makeState())
        await store.send(.pageTabBarPointerHoverChanged(true))
        await store.send(.pageTabBarPointerHoverChanged(false))
    }

    @Test func hidingBarClearsPointerHover() async {
        var state = makeState()
        state.isPageTabBarRevealed = true
        state.isPointerOverPageTabBar = true
        let store = makeStore(state)
        await store.send(.pageTabBarRevealChanged(false)) {
            $0.isPageTabBarRevealed = false
            $0.isPointerOverPageTabBar = false
        }
    }
}
