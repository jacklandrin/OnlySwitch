import Foundation
import ComposableArchitecture
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct GlobalSettingsMembershipTests {
    @Test func membershipEmitsDelegateWithoutChangingRequiredSetup() async {
        let store = TestStore(initialState: GlobalSettingsFeature.State(isSetupRequired: true)) { GlobalSettingsFeature() }
        let originalState = store.state
        await store.send(.membershipTapped)
        await store.receive(.delegate(.openMembership))
        #expect(store.state == originalState)
    }
}

@MainActor
struct GlobalSettingsTabTests {
    @Test func tabTogglesAreIndependentAndSaveInOrder() async {
        let saved = LockIsolated<[RemoteTabConfiguration]>([])
        let store = TestStore(initialState: GlobalSettingsFeature.State(tabConfiguration: .init())) {
            GlobalSettingsFeature()
        } withDependencies: {
            $0.remoteTabPreferences.save = { configuration in saved.withValue { $0.append(configuration) } }
        }
        var expected = RemoteTabConfiguration()
        for page in [RemoteAppPage.systemMonitor, .codexUsage, .claudeUsage] {
            expected.setVisibility(false, for: page)
            let configuration = expected
            await store.send(.tabVisibilityChanged(page, false)) { $0.tabConfiguration = configuration }
            await store.receive(.delegate(.tabConfigurationChanged(configuration)))
        }
        #expect(saved.value.count == 3)
        #expect(saved.value.first == .init(showsSystemMonitor: false))
        #expect(saved.value.last == expected)
        #expect(expected.visiblePages == [.customize, .controls, .trackpad, .soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .aphrodite])
        await store.send(.tabVisibilityChanged(.codexUsage, true)) { $0.tabConfiguration.showsCodexUsage = true }
        expected.showsCodexUsage = true
        await store.receive(.delegate(.tabConfigurationChanged(expected)))
        #expect(saved.value.last == expected)
        #expect(expected.visiblePages == [.customize, .controls, .trackpad, .soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .codexUsage, .aphrodite])
    }

    @Test func controlsCannotBeHidden() async {
        let saved = LockIsolated<[RemoteTabConfiguration]>([])
        let store = TestStore(initialState: GlobalSettingsFeature.State(tabConfiguration: .init())) {
            GlobalSettingsFeature()
        } withDependencies: {
            $0.remoteTabPreferences.save = { configuration in saved.withValue { $0.append(configuration) } }
        }
        await store.send(.tabVisibilityChanged(.controls, false))
        #expect(saved.value.isEmpty)
        #expect(store.state.tabConfiguration.isVisible(.controls))
    }

    @Test func unchangedVisibilityDoesNotSaveOrNotify() async {
        let saved = LockIsolated<[RemoteTabConfiguration]>([])
        let store = TestStore(initialState: GlobalSettingsFeature.State(tabConfiguration: .init())) {
            GlobalSettingsFeature()
        } withDependencies: {
            $0.remoteTabPreferences.save = { configuration in saved.withValue { $0.append(configuration) } }
        }
        await store.send(.tabVisibilityChanged(.brightness, true))
        #expect(saved.value.isEmpty)
    }

    @Test(arguments: [RemoteAppPage.soundMixer, .brightness, .menuBarSpacing, .homeAssistant, .screenshots, .aphrodite])
    func plusTabsCanBeHidden(page: RemoteAppPage) async {
        let saved = LockIsolated<[RemoteTabConfiguration]>([])
        let store = TestStore(initialState: GlobalSettingsFeature.State(tabConfiguration: .init())) {
            GlobalSettingsFeature()
        } withDependencies: {
            $0.remoteTabPreferences.save = { configuration in saved.withValue { $0.append(configuration) } }
        }
        var expected = RemoteTabConfiguration()
        expected.setVisibility(false, for: page)
        let configuration = expected
        await store.send(.tabVisibilityChanged(page, false)) { $0.tabConfiguration = configuration }
        await store.receive(.delegate(.tabConfigurationChanged(configuration)))
        #expect(saved.value == [configuration])
        #expect(configuration.visiblePages.contains(page) == false)
    }

    @Test func preferencesDefaultToVisibleAndReloadSavedChoices() throws {
        let suite = "RemoteTabPreferencesTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults) == .init())
        defaults.set(false, forKey: "tabs.showsSystemMonitor")
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: defaults) == .init(showsSystemMonitor: false))
        let configuration = RemoteTabConfiguration(showsSystemMonitor: true, showsCodexUsage: false, showsClaudeUsage: false)
        RemoteTabPreferencesClient.save(configuration, defaults: defaults)
        let reopened = try #require(UserDefaults(suiteName: suite))
        #expect(RemoteTabPreferencesClient.preferenceSeed(defaults: reopened) == configuration)
    }
}

@MainActor
struct GlobalSettingsSkywalkTests {
    /// Turning it on may need Plus and the microphone first, so the page only passes the wish on.
    @Test(arguments: [true, false])
    func theToggleIsPassedOnWithoutChangingThePreference(isOn: Bool) async {
        let defaults = UserDefaults.skywalkTest()
        let state = withDependencies { $0.defaultAppStorage = defaults } operation: {
            GlobalSettingsFeature.State(tabConfiguration: .init(), showsSkywalkSection: true)
        }
        let store = TestStore(initialState: state) { GlobalSettingsFeature() } withDependencies: { $0.defaultAppStorage = defaults }
        await store.send(.skywalkButtonToggled(isOn))
        await store.receive(.delegate(.skywalkButtonToggled(isOn)))
        #expect(store.state.showsSkywalkButton == false && defaults.object(forKey: "onlyremoteShowsSkywalkButton") as? Bool != true)
    }

    @Test func theToggleShowsWhatWasTurnedOnElsewhere() {
        let defaults = UserDefaults.skywalkTest()
        let (settings, skywalk) = withDependencies { $0.defaultAppStorage = defaults } operation: {
            (GlobalSettingsFeature.State(tabConfiguration: .init(), showsSkywalkSection: true), RemoteSkywalkFeature.State())
        }
        #expect(settings.showsSkywalkButton == false)
        skywalk.$showsButton.withLock { $0 = true }
        #expect(settings.showsSkywalkButton)
    }

    /// There is no Mac yet.
    @Test func theSetupPageHasNoSkywalkSection() {
        #expect(GlobalSettingsFeature.State(isSetupRequired: true).showsSkywalkSection == false)
        #expect(RemoteAppFeature.State(hasCompletedInitialSetup: false).requiredGlobalSettings?.showsSkywalkSection == false)
    }
}
