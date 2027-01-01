import ComposableArchitecture
import Foundation
import OnlyAgent
import OnlyControl
import SystemMonitor
import Testing
@testable import AppFeature

@MainActor
struct OnlyControlModulesLifecycleTests {
    private func catalog() -> [OnlyControlCatalogEntry] {
        [.init(kind: .systemStatus(.cpu), title: "CPU", symbolName: "cpu", iconData: nil, legacyOrderKey: nil, defaultWeight: 0),
         .init(kind: .soundMixer(.system), title: "System Volume", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0),
         .init(kind: .brightness, title: "Brightness", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0),
         .init(kind: .menuBarSpacing, title: "Menu Bar Spacing", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0),
         .init(kind: .mediaPlayer(.radio), title: "Radio", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0)]
    }

    /// A visible window on the Controls page. `.showControl` is avoided on purpose: it refreshes the
    /// dashboard and AirPods through live singletons, which would also replace the test catalog.
    /// The radio module is auto-included, so layouts that should not poll now-playing remove it.
    private func visibleState(entries: [OnlyControlLayout.Entry], removedIDs: Set<String> = ["media.radio"]) -> OnlyControlReducer.State {
        var state = OnlyControlReducer.State()
        state.isWindowVisible = true
        state.blurRadius = 0
        state.opacity = 1
        state.layout = .init(layout: .init(entries: entries, removedIDs: removedIDs), storage: .loaded, catalog: catalog())
        return state
    }

    /// The demand of edit mode: the gallery lists the entities of Home Assistant.
    private static var galleryOnly: OnlyControlModuleDemand {
        var demand = OnlyControlModuleDemand.none
        demand.homeAssistant = true
        return demand
    }

    @Test func statusModuleStartsMonitorAndHidingStopsIt() async {
        let store = TestStore(initialState: visibleState(entries: [.init(id: "status.cpu", size: .small)])) { OnlyControlReducer() } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.updateModuleDemand)
        await store.skipReceivedActions()
        #expect(store.state.moduleDemand.systemStatus)
        #expect(store.state.systemMonitor.isVisible)
        await store.send(.hideControl)
        await store.skipReceivedActions()
        #expect(store.state.isWindowVisible == false)
        #expect(store.state.moduleDemand == .none)
        #expect(!store.state.systemMonitor.isVisible)
        await store.finish()
    }

    @Test func statusModuleKeepsMonitorVisibleWhenSwitchingToTheMonitorTab() async {
        let store = TestStore(initialState: visibleState(entries: [.init(id: "status.cpu", size: .small)])) { OnlyControlReducer() } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.updateModuleDemand); await store.skipReceivedActions()
        await store.send(.selectedSectionChanged(.systemMonitor)); await store.skipReceivedActions()
        #expect(store.state.moduleDemand == .none)
        #expect(store.state.systemMonitor.isVisible)
        await store.send(.selectedSectionChanged(.soundMixer)); await store.skipReceivedActions()
        #expect(!store.state.systemMonitor.isVisible)
        await store.finish()
    }

    @Test func updatingDemandWithoutChangesSendsNothing() async {
        let calls = LockIsolated(0)
        let store = TestStore(initialState: visibleState(entries: [])) { OnlyControlReducer() } withDependencies: {
            $0.onlyControlModuleHost.setSoundMixerActive = { _ in calls.withValue { $0 += 1 } }
            $0.onlyControlModuleHost.setBrightnessActive = { _ in calls.withValue { $0 += 1 } }
            $0.onlyControlModuleHost.setMenuBarSpacingActive = { _ in calls.withValue { $0 += 1 } }
            $0.onlyControlModuleHost.setHomeAssistantActive = { _ in calls.withValue { $0 += 1 } }
        }
        // Exhaustive: an unchanged demand must not emit any action or state change.
        await store.send(.updateModuleDemand)
        await store.finish()
        #expect(calls.value == 0)
    }

    @Test func mixerLeaseFollowsDemand() async {
        let calls = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: visibleState(entries: [.init(id: "mixer.system", size: .wide)])) { OnlyControlReducer() } withDependencies: {
            $0.onlyControlModuleHost.setSoundMixerActive = { active in calls.withValue { $0.append(active) } }
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.updateModuleDemand)
        await store.send(.updateModuleDemand) // unchanged: no second lease
        await store.send(.selectedSectionChanged(.soundMixer)); await store.skipReceivedActions()
        await store.send(.selectedSectionChanged(.controls)); await store.skipReceivedActions()
        await store.send(.hideControl); await store.skipReceivedActions()
        await store.finish()
        #expect(calls.value == [true, false, true, false])
    }

    @Test func brightnessHostFollowsDemand() async {
        let calls = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: visibleState(entries: [.init(id: "brightness", size: .wide)])) { OnlyControlReducer() } withDependencies: {
            $0.onlyControlModuleHost.setBrightnessActive = { active in calls.withValue { $0.append(active) } }
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.updateModuleDemand)
        #expect(store.state.moduleDemand.brightness)
        await store.send(.hideControl); await store.skipReceivedActions()
        await store.finish()
        #expect(calls.value == [true, false])
    }

    @Test func menuBarSpacingHostFollowsDemand() async {
        let calls = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: visibleState(entries: [.init(id: "menuBarSpacing", size: .wide)])) { OnlyControlReducer() } withDependencies: {
            $0.onlyControlModuleHost.setMenuBarSpacingActive = { active in calls.withValue { $0.append(active) } }
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.updateModuleDemand)
        #expect(store.state.moduleDemand.menuBarSpacing)
        await store.send(.updateModuleDemand) // unchanged: the host is not registered twice
        await store.send(.hideControl); await store.skipReceivedActions()
        await store.finish()
        #expect(calls.value == [true, false])
    }

    @Test func removingAModuleInEditModeDoesNotRestartItsLifecycle() async {
        let calls = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: visibleState(entries: [.init(id: "mixer.system", size: .wide)])) { OnlyControlReducer() } withDependencies: {
            $0.onlyControlModuleHost.setSoundMixerActive = { active in calls.withValue { $0.append(active) } }
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.updateModuleDemand)
        await store.send(.layout(.editTapped)); await store.skipReceivedActions()
        await store.send(.layout(.removeTapped(id: "mixer.system")))
        await store.send(.layout(.doneTapped)); await store.skipReceivedActions()
        await store.finish()
        #expect(store.state.moduleDemand.soundMixer == false)
        #expect(calls.value == [true, false])
    }

    @Test func editModeSuspendsDemandAndHidingEndsEditing() async {
        let store = TestStore(initialState: visibleState(entries: [.init(id: "status.cpu", size: .small)])) { OnlyControlReducer() } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.updateModuleDemand); await store.skipReceivedActions()
        #expect(store.state.systemMonitor.isVisible)
        await store.send(.layout(.editTapped)); await store.skipReceivedActions()
        #expect(store.state.layout.isEditing)
        #expect(store.state.moduleDemand == Self.galleryOnly)
        #expect(!store.state.systemMonitor.isVisible)
        await store.send(.layout(.searchQueryChanged("cpu")))
        await store.send(.hideControl); await store.skipReceivedActions()
        #expect(store.state.layout.isEditing == false)
        #expect(store.state.layout.searchQuery == "")
        await store.finish()
    }

    @Test func doneEditingRestoresDemand() async {
        let store = TestStore(initialState: visibleState(entries: [.init(id: "status.cpu", size: .small)])) { OnlyControlReducer() } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.layout(.editTapped)); await store.skipReceivedActions()
        #expect(store.state.moduleDemand == Self.galleryOnly)
        await store.send(.layout(.doneTapped)); await store.skipReceivedActions()
        #expect(store.state.moduleDemand.systemStatus)
        #expect(store.state.systemMonitor.isVisible)
        await store.send(.hideControl); await store.skipReceivedActions()
        await store.finish()
    }

    @Test func addingAStatusModuleStartsTheMonitorImmediately() async {
        let store = TestStore(initialState: visibleState(entries: [])) { OnlyControlReducer() } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.layout(.editTapped)); await store.skipReceivedActions()
        await store.send(.layout(.addTapped(.systemStatus(.cpu))))
        #expect(!store.state.systemMonitor.isVisible) // still editing
        await store.send(.layout(.doneTapped)); await store.skipReceivedActions()
        #expect(store.state.systemMonitor.isVisible)
        await store.send(.hideControl); await store.skipReceivedActions()
        await store.finish()
    }

    @Test func mediaModulesActivateNowPlaying() async {
        let store = TestStore(initialState: visibleState(entries: [.init(id: "media.radio", size: .wide)], removedIDs: [])) {
            OnlyControlReducer()
        } withDependencies: {
            $0.continuousClock = TestClock()   // NowPlayingFeature polls with the clock
            $0.nowPlaying = .init(snapshot: { .idle($0, access: .notRequired) })
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.updateModuleDemand); await store.skipReceivedActions()
        #expect(store.state.nowPlaying.activeSources == [.radio])
        await store.send(.selectedSectionChanged(.soundMixer)); await store.skipReceivedActions()
        #expect(store.state.nowPlaying.activeSources.isEmpty)
        await store.finish()
    }

    @Test func monitorTabBehaviourIsUnchangedWithoutStatusModules() async {
        let store = TestStore(initialState: OnlyControlReducer.State()) { OnlyControlReducer() } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        await store.send(.selectedSectionChanged(.systemMonitor)) { $0.selectedSection = .systemMonitor }
        await store.receive(\.systemMonitor) {
            $0.systemMonitor.isVisible = true
            $0.systemMonitor.isSampling = true
        }
        await store.send(.selectedSectionChanged(.controls)) { $0.selectedSection = .controls }
        await store.receive(\.systemMonitor) {
            $0.systemMonitor.isVisible = false
            $0.systemMonitor.isSampling = false
        }
        await store.finish()
    }

    @Test(arguments: [
        (nil as TimeInterval?, true),
        (-60, false),
        (-299, false),
        (-300, true),
        (-301, true),
        (-86_400, true),
    ])
    func usageFetchIsThrottledToFiveMinutes(offset: TimeInterval?, expected: Bool) {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let lastFetchedAt = offset.map { now.addingTimeInterval($0) }
        #expect(OnlyControlUsageRefreshPolicy.shouldRefresh(lastFetchedAt: lastFetchedAt, now: now) == expected)
    }

    @Test func newStateFieldsParticipateInEquality() {
        let lhs = OnlyControlReducer.State()
        var rhs = lhs
        #expect(lhs == rhs)
        rhs.isWindowVisible = true; #expect(lhs != rhs)
        rhs = lhs; rhs.availableSections = [.controls, .brightness]; #expect(lhs != rhs)
        rhs = lhs; rhs.layout.isEditing = true; #expect(lhs != rhs)
        rhs = lhs; rhs.layout.layout.entries = [.init(id: "status.cpu", size: .small)]; #expect(lhs != rhs)
        rhs = lhs; rhs.nowPlaying.activeSources = [.radio]; #expect(lhs != rhs)
        rhs = lhs; rhs.claudeUsage.isRefreshing = true; #expect(lhs != rhs)
        rhs = lhs; rhs.codexUsage.isRefreshing = true; #expect(lhs != rhs)
        rhs = lhs; rhs.moduleDemand.brightness = true; #expect(lhs != rhs)
        rhs = lhs; rhs.moduleDemand.menuBarSpacing = true; #expect(lhs != rhs)
        rhs = lhs; rhs.moduleDemand.homeAssistant = true; #expect(lhs != rhs)
        rhs = lhs; rhs.airPodsLevels = [.init(component: .left, fraction: 1)]; #expect(lhs != rhs)
    }

    @Test func newStateFieldDefaults() {
        let state = OnlyControlReducer.State()
        #expect(state.isWindowVisible == false)
        #expect(state.availableSections == [.controls])
        #expect(state.layout == OnlyControlLayoutFeature.State())
        #expect(state.nowPlaying == NowPlayingFeature.State())
        #expect(state.moduleDemand == .none)
        #expect(state.airPodsLevels.isEmpty)
    }
}
