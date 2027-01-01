import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteAppFeatureCustomizeTests {
    private let studio = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000501")!, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let laptop = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000502")!, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let sessionID = UUID(uuidString: "00000000-0000-0000-0000-0000000005AA")!

    private let mixerSnapshot = RemoteSoundMixerSnapshot(revision: 1, isEnabled: true, systemVolume: 30, output: nil, apps: [
        .init(id: "com.apple.Music", name: "Music", volume: 50, isMuted: false),
    ])
    private let brightnessSnapshot = RemoteBrightnessSnapshot(revision: 1, displays: [
        .init(id: 1, name: "Built-in Retina Display", control: .native, level: 0.7, hasError: false),
    ])

    /// Customize is shown and active for `studio` with the given entries loaded.
    private func customizeState(_ entries: [MacCustomizeLayout.Entry]) -> RemoteAppFeature.State {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        state.pairedMacs = [studio]
        state.selectedMacID = studio.id
        state.connectedMacIDs = [studio.id]
        state.selectedPage = .customize
        state.customize.isActive = true
        state.customize.macID = studio.id
        state.customize.loadGeneration = 1
        state.customize.layout = MacCustomizeLayout(macID: studio.id, entries: entries)
        state.customize.storage = .loaded
        state.plusAccess.hasResolvedEntitlement = true
        return state
    }

    /// Sound Mixer, Brightness and Menu Bar Spacing already streaming live data for `studio`, as they are while Customize shows sliders.
    private func streamingSliderState(entitled: Bool) -> RemoteAppFeature.State {
        var state = customizeState([
            .init(id: "mixer.system", size: .wide),
            .init(id: "mixer.app.com.apple.Music", size: .wide),
            .init(id: "brightness.1", size: .wide),
            .init(id: "menuBarSpacing", size: .wide),
        ])
        state.soundMixer.isEntitled = entitled
        state.soundMixer.selectedMacID = studio.id
        state.soundMixer.connectionState = .authenticated
        state.soundMixer.isVisible = true
        state.soundMixer.isStreamRequested = true
        state.soundMixer.isStreaming = true
        state.soundMixer.snapshot = mixerSnapshot
        state.brightness.isEntitled = entitled
        state.brightness.selectedMacID = studio.id
        state.brightness.connectionState = .authenticated
        state.brightness.isVisible = true
        state.brightness.isStreamRequested = true
        state.brightness.isStreaming = true
        state.brightness.snapshot = brightnessSnapshot
        state.menuBarSpacing.isEntitled = entitled
        state.menuBarSpacing.selectedMacID = studio.id
        state.menuBarSpacing.connectionState = .authenticated
        state.menuBarSpacing.isVisible = true
        state.menuBarSpacing.isStreamRequested = true
        state.menuBarSpacing.isStreaming = true
        state.menuBarSpacing.snapshot = .fixture()
        return state
    }

    private func dashboardState(_ descriptors: [RemoteControlDescriptor], tiles: [RemoteControlID] = []) -> DashboardFeature.State {
        var dashboard = DashboardFeature.State(
            pairedMacs: [studio],
            selectedMacID: studio.id,
            descriptors: IdentifiedArray(uniqueElements: descriptors),
            orderedSelectedIDs: tiles,
            connectionState: .authenticated,
            isActive: true
        )
        dashboard.activeSessionID = sessionID
        return dashboard
    }

    private static func descriptor(
        _ id: RemoteControlID,
        _ title: String,
        behavior: RemoteControlDescriptor.Behavior = .button,
        destructive: Bool = false
    ) -> RemoteControlDescriptor {
        .init(id: id, title: title, behavior: behavior, icon: .systemSymbol("command"), isAvailable: true,
              unavailableReason: nil, isDestructive: destructive, supportsStatus: false, supportsSecondaryInformation: false)
    }

    // MARK: Launch page and routing

    @Test func customizeIsTheLaunchPageUnlessHidden() {
        #expect(RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init()).selectedPage == .customize)
        #expect(RemoteAppFeature.State(hasCompletedInitialSetup: false, tabConfiguration: .init()).selectedPage == .customize)
        var hidden = RemoteTabConfiguration()
        hidden.showsCustomize = false
        #expect(RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: hidden).selectedPage == .controls)
        // A fresh state never starts Customize work on its own.
        #expect(RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init()).customize == RemoteCustomizeFeature.State())
    }

    @Test func operationsMapToTheOwningTabsOwnActions() {
        #expect(RemoteCustomizeOperation.controlTapped(.darkMode).ownerAction == .dashboard(.tileTapped(.darkMode)))
        #expect(RemoteCustomizeOperation.volumeChanged(target: "a", value: 3).ownerAction == .soundMixer(.volumeChanged(target: "a", value: 3)))
        #expect(RemoteCustomizeOperation.volumeCommitted(target: "a").ownerAction == .soundMixer(.volumeCommitted(target: "a")))
        #expect(RemoteCustomizeOperation.muteToggled(appID: "a").ownerAction == .soundMixer(.muteToggled(appID: "a")))
        #expect(RemoteCustomizeOperation.brightnessChanged(displayID: 1, level: 0.5).ownerAction == .brightness(.levelChanged(displayID: 1, level: 0.5)))
        #expect(RemoteCustomizeOperation.brightnessCommitted(displayID: 1).ownerAction == .brightness(.levelCommitted(displayID: 1)))
        #expect(RemoteCustomizeOperation.menuBarSpacingChanged(6).ownerAction == .menuBarSpacing(.spacingChanged(6)))
        #expect(RemoteCustomizeOperation.menuBarSpacingCommitted.ownerAction == .menuBarSpacing(.spacingCommitted))
        #expect(RemoteCustomizeOperation.homeAssistantAction(entityID: "light.a", .turnOn).ownerAction
            == .homeAssistant(.actionTapped(entityID: "light.a", .turnOn)))
        #expect(RemoteCustomizeOperation.homeAssistantBrightnessChanged(entityID: "light.a", percent: 5).ownerAction
            == .homeAssistant(.brightnessChanged(entityID: "light.a", percent: 5)))
        #expect(RemoteCustomizeOperation.homeAssistantBrightnessCommitted(entityID: "light.a").ownerAction
            == .homeAssistant(.brightnessCommitted(entityID: "light.a")))
        #expect(RemoteCustomizeOperation.agentUsageRefreshTapped(.codex).ownerAction == .codexUsage(.refreshTapped))
        #expect(RemoteCustomizeOperation.agentUsageRefreshTapped(.claude).ownerAction == .claudeUsage(.refreshTapped))
        #expect(RemoteCustomizeOperation.mediaCommand(.radioPlayer, .next).ownerAction == .dashboard(.mediaCommandTapped(.radioPlayer, .next)))
    }

    // MARK: Activation, selection and subscriptions

    @Test func showingCustomizeLoadsTheMacsLayoutStartsTheDashboardAndSubscribesPlacedControls() async {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        state.pairedMacs = [studio]
        state.selectedMacID = studio.id
        let stored = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "control.builtIn.2", size: .small)])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.loadCustomizeLayout = { _ in stored }
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.loadStatuses = { _ in nil }
        }
        store.exhaustivity = .off

        await store.send(.customize(.task))
        await store.settle()
        #expect(store.state.customize.isActive)
        #expect(store.state.customize.macID == studio.id)
        #expect(store.state.customize.layout == stored)
        #expect(store.state.customize.storage == .loaded)
        #expect(store.state.dashboard.isActive)
        #expect(store.state.dashboard.selectedMacID == studio.id)
        #expect(store.state.dashboard.extraSubscriptionControlIDs == [.darkMode])
    }

    @Test func placedControlsAreUnionedIntoTheLiveSubscription() async {
        let subscriptions = DashboardSubscriptionRecorder()
        var state = customizeState([])
        state.customize.layout = nil
        state.customize.storage = .notLoaded
        state.dashboard = dashboardState(
            [Self.descriptor(.darkMode, "Dark Mode", behavior: .switch), Self.descriptor(.mute, "Mute", behavior: .switch)],
            tiles: [.darkMode]
        )
        state.dashboard.hasAcceptedLiveCatalog = true
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.subscribe = { await subscriptions.record($0) }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [
            .init(id: "control.builtIn.8", size: .small), .init(id: "control.builtIn.16384", size: .small),
        ])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.dashboard.extraSubscriptionControlIDs == [.mute, .emptyTrash])
        #expect(await subscriptions.values == [[.darkMode, .mute]])

        await store.send(.customize(.removeTapped(id: "control.builtIn.8")))
        await store.settle()
        #expect(store.state.dashboard.extraSubscriptionControlIDs == [.emptyTrash])
        #expect(await subscriptions.values == [[.darkMode, .mute], [.darkMode]])
    }

    @Test func switchingMacsReloadsAnActiveCustomizePage() async {
        var state = customizeState([.init(id: "control.builtIn.2", size: .small)])
        state.pairedMacs = [studio, laptop]
        state.dashboard.extraSubscriptionControlIDs = [.darkMode]
        let loaded = LockIsolated<[UUID]>([])
        let saved = LockIsolated<[MacCustomizeLayout]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.select = { _ in }
            $0.remotePersistence.saveAppState = { _ in }
            $0.remotePersistence.loadSystemMonitorLayout = { _ in nil }
            $0.remotePersistence.loadAphroditeLibrary = { _ in nil }
            $0.remotePersistence.loadCustomizeLayout = { id in loaded.withValue { $0.append(id) }; return nil }
            $0.remotePersistence.loadLayout = { _ in nil }
            $0.remotePersistence.loadCatalog = { _ in nil }
            $0.remotePersistence.saveCustomizeLayout = { layout in saved.withValue { $0.append(layout) } }
        }
        store.exhaustivity = .off

        await store.send(.macSelected(laptop.id))
        await store.settle()
        #expect(store.state.customize.macID == laptop.id)
        #expect(store.state.customize.layout == RemoteDefaultControls.customize(macID: laptop.id, catalog: nil))
        #expect(store.state.customize.storage == .loaded)
        #expect(loaded.value == [laptop.id])
        #expect(saved.value == [RemoteDefaultControls.customize(macID: laptop.id, catalog: nil)])
        // Subscriptions follow the laptop's fresh defaults rather than the studio's old arrangement.
        #expect(store.state.dashboard.extraSubscriptionControlIDs == Set(RemoteDefaultControls.orderedIDs))
    }

    @Test func clearingTheSelectionUnloadsCustomize() async throws {
        var state = customizeState([.init(id: "mixer.system", size: .wide)])
        state.path.append(.globalSettings(.init()))
        let pathID = try #require(state.path.ids.last)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.select = { _ in }
            $0.remotePersistence.saveAppState = { _ in }
            $0.remotePersistence.loadAphroditeLibrary = { _ in nil }
        }
        store.exhaustivity = .off

        await store.send(.path(.element(id: pathID, action: .globalSettings(.delegate(.allMacsRemoved)))))
        await store.settle()
        #expect(store.state.selectedMacID == nil)
        #expect(store.state.customize.macID == nil)
        #expect(store.state.customize.layout == nil)
        #expect(store.state.customize.storage == .notLoaded)
    }

    @Test func inactiveCustomizeIgnoresSelectionChanges() async {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        state.pairedMacs = [studio, laptop]
        state.selectedMacID = studio.id
        let loaded = LockIsolated<[UUID]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.select = { _ in }
            $0.remotePersistence.saveAppState = { _ in }
            $0.remotePersistence.loadSystemMonitorLayout = { _ in nil }
            $0.remotePersistence.loadAphroditeLibrary = { _ in nil }
            $0.remotePersistence.loadCustomizeLayout = { id in loaded.withValue { $0.append(id) }; return nil }
        }
        store.exhaustivity = .off

        await store.send(.macSelected(laptop.id))
        await store.settle()
        #expect(loaded.value.isEmpty)
        #expect(store.state.customize == RemoteCustomizeFeature.State())
    }

    // MARK: Streaming demand

    @Test func placedSlidersStreamOnlyWhileCustomizeIsShown() async {
        var state = customizeState([])
        state.customize.layout = nil
        state.customize.storage = .notLoaded
        state.soundMixer.selectedMacID = studio.id
        state.soundMixer.connectionState = .authenticated
        state.brightness.selectedMacID = studio.id
        state.brightness.connectionState = .authenticated
        let mixer = LockIsolated<[Bool]>([])
        let brightness = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSoundMixerStreaming = { enabled in mixer.withValue { $0.append(enabled) } }
            $0.remoteConnection.setBrightnessStreaming = { enabled in brightness.withValue { $0.append(enabled) } }
            $0.remoteSubscription.currentEntitlement = { .inactive }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [
            .init(id: "mixer.system", size: .wide), .init(id: "brightness.1", size: .wide),
        ])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.soundMixer.isVisible)
        #expect(store.state.soundMixer.isStreaming)
        #expect(store.state.brightness.isVisible)
        #expect(store.state.brightness.isStreaming)
        #expect(mixer.value == [true])
        #expect(brightness.value == [true])

        await store.send(.pageSelected(.controls))
        await store.settle()
        #expect(store.state.soundMixer.isVisible == false)
        #expect(store.state.brightness.isVisible == false)
        #expect(mixer.value == [true, false])
        #expect(brightness.value == [true, false])

        await store.send(.pageSelected(.customize))
        await store.settle()
        #expect(mixer.value == [true, false, true])
        #expect(brightness.value == [true, false, true])
    }

    @Test func customizeWithoutSlidersDoesNotStream() async {
        var state = customizeState([])
        state.customize.layout = nil
        state.customize.storage = .notLoaded
        state.soundMixer.selectedMacID = studio.id
        state.soundMixer.connectionState = .authenticated
        state.brightness.selectedMacID = studio.id
        state.brightness.connectionState = .authenticated
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSoundMixerStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remoteConnection.setBrightnessStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "control.builtIn.2", size: .small)])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.soundMixer.isVisible == false)
        #expect(store.state.brightness.isVisible == false)
        #expect(streaming.value.isEmpty)
    }

    @Test func removingTheLastSliderStopsItsStream() async {
        var state = streamingSliderState(entitled: true)
        state.customize.layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "brightness.1", size: .wide)])
        state.soundMixer.isVisible = false
        state.soundMixer.isStreamRequested = false
        state.soundMixer.isStreaming = false
        state.menuBarSpacing.isVisible = false
        state.menuBarSpacing.isStreamRequested = false
        state.menuBarSpacing.isStreaming = false
        let brightness = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setBrightnessStreaming = { enabled in brightness.withValue { $0.append(enabled) } }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.customize(.removeTapped(id: "brightness.1")))
        await store.settle()
        #expect(store.state.brightness.isVisible == false)
        #expect(brightness.value == [false])
    }

    /// The page and the module share one stream.
    @Test func menuBarSpacingKeepsOneStreamBetweenCustomizeAndItsPage() async {
        var state = customizeState([])
        state.customize.layout = nil
        state.customize.storage = .notLoaded
        state.menuBarSpacing.selectedMacID = studio.id
        state.menuBarSpacing.connectionState = .authenticated
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setMenuBarSpacingStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remoteSubscription.currentEntitlement = { .inactive }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "menuBarSpacing", size: .wide)])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.menuBarSpacing.isStreaming)
        #expect(streaming.value == [true])

        await store.send(.pageSelected(.menuBarSpacing))
        await store.settle()
        #expect(store.state.menuBarSpacing.isStreaming)
        #expect(streaming.value == [true])

        await store.send(.pageSelected(.controls))
        await store.settle()
        #expect(store.state.menuBarSpacing.isVisible == false)
        #expect(streaming.value == [true, false])
    }

    @Test func backgroundingPausesCustomizeSliderStreams() async {
        let state = streamingSliderState(entitled: false)
        let mixer = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSoundMixerStreaming = { enabled in mixer.withValue { $0.append(enabled) } }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
            $0.remoteConnection.setMenuBarSpacingStreaming = { _ in }
            $0.remoteConnection.setForegrounded = { _ in }
            $0.remoteIdleTimer.setIdleTimerDisabled = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.scenePhaseChanged(false))
        await store.settle()
        #expect(store.state.soundMixer.isVisible == false)
        #expect(store.state.brightness.isVisible == false)
        #expect(mixer.value == [false])

        await store.send(.scenePhaseChanged(true))
        await store.settle()
        #expect(store.state.soundMixer.isVisible)
        #expect(store.state.brightness.isVisible)
        #expect(mixer.value == [false, true])
    }

    @Test func placedSlidersStreamEvenWhenTheirTabIsHidden() async {
        var state = customizeState([])
        state.customize.layout = nil
        state.customize.storage = .notLoaded
        state.tabConfiguration.setVisibility(false, for: .soundMixer)
        state.soundMixer.selectedMacID = studio.id
        state.soundMixer.connectionState = .authenticated
        let mixer = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSoundMixerStreaming = { enabled in mixer.withValue { $0.append(enabled) } }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "mixer.system", size: .wide)])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.soundMixer.isStreaming)
        #expect(mixer.value == [true])
    }

    // MARK: Paywall on operate

    @Test func nonSubscribersMovingAPlacedVolumeSliderGetTheSoundMixerPaywall() async {
        let sent = LockIsolated<[RemoteSoundMixerCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: false)) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.sendSoundMixer = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40))))
        await store.receive(.soundMixer(.delegate(.plusRequired)))
        await store.settle()
        #expect(store.state.paywall != nil)
        #expect(store.state.paywallFeature == .soundMixer)
        #expect(store.state.soundMixer.draftVolumes.isEmpty)
        #expect(sent.value.isEmpty)
    }

    @Test(arguments: [
        (RemoteCustomizeOperation.volumeChanged(target: "com.apple.Music", value: 10), RemotePlusFeature.soundMixer),
        (.muteToggled(appID: "com.apple.Music"), .soundMixer),
        (.brightnessChanged(displayID: 1, level: 0.2), .brightness),
        (.menuBarSpacingChanged(6), .menuBarSpacing),
    ])
    func nonSubscribersOperatingAPlusModuleGetThatFeaturesPaywall(
        operation: RemoteCustomizeOperation,
        feature: RemotePlusFeature
    ) async {
        let mixerCommands = LockIsolated<[RemoteSoundMixerCommand]>([])
        let brightnessCommands = LockIsolated<[RemoteBrightnessCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: false)) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.sendSoundMixer = { command in mixerCommands.withValue { $0.append(command) } }
            $0.remoteConnection.sendBrightness = { command in brightnessCommands.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(operation)))
        await store.settle()
        #expect(store.state.paywall != nil)
        #expect(store.state.paywallFeature == feature)
        #expect(mixerCommands.value.isEmpty)
        #expect(brightnessCommands.value.isEmpty)
    }

    @Test func releasingASliderWithoutPlusNeitherSendsNorOpensThePaywall() async {
        let mixerCommands = LockIsolated<[RemoteSoundMixerCommand]>([])
        let brightnessCommands = LockIsolated<[RemoteBrightnessCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: false)) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.sendSoundMixer = { command in mixerCommands.withValue { $0.append(command) } }
            $0.remoteConnection.sendBrightness = { command in brightnessCommands.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.volumeCommitted(target: RemoteSoundMixerFeature.systemKey))))
        await store.send(.customize(.moduleOperated(.brightnessCommitted(displayID: 1))))
        await store.settle()
        #expect(store.state.paywall == nil)
        #expect(mixerCommands.value.isEmpty)
        #expect(brightnessCommands.value.isEmpty)
    }

    @Test func nonSubscribersCanPlaceBrightnessButOperatingItOpensTheBrightnessPaywall() async {
        let sent = LockIsolated<[RemoteBrightnessCommand]>([])
        let store = TestStore(initialState: customizeState([])) { RemoteAppFeature() } withDependencies: {
            $0.remotePersistence.saveCustomizeLayout = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.sendBrightness = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.editTapped))
        await store.send(.customize(.addTapped(.init(kind: .brightness(displayID: 1), title: "Built-in Retina Display", icon: .systemSymbol("laptopcomputer")))))
        await store.settle()
        #expect(store.state.paywall == nil)
        #expect(store.state.customize.modules.map(\.id) == ["brightness.1"])

        await store.send(.customize(.doneTapped))
        await store.send(.customize(.moduleOperated(.brightnessChanged(displayID: 1, level: 0.4))))
        await store.settle()
        #expect(store.state.paywall != nil)
        #expect(store.state.paywallFeature == .brightness)
        #expect(sent.value.isEmpty)
    }

    @Test func subscribersMovingAPlacedVolumeSliderChangeTheMac() async {
        let clock = TestClock()
        let sent = LockIsolated<[RemoteSoundMixerCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: true)) { RemoteAppFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.remoteConnection.sendSoundMixer = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40))))
        await store.receive(\.soundMixer.volumeChanged)
        #expect(store.state.soundMixer.draftVolumes[RemoteSoundMixerFeature.systemKey] == 40)
        await clock.advance(by: RemoteSoundMixerFeature.debounce)
        await store.receive(\.soundMixer.commandFinished)
        #expect(sent.value == [.setSystemVolume(40)])
        #expect(store.state.paywall == nil)
    }

    @Test func subscribersMovingAPlacedBrightnessSliderChangeTheMac() async {
        let clock = TestClock()
        let sent = LockIsolated<[RemoteBrightnessCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: true)) { RemoteAppFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.remoteConnection.sendBrightness = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.brightnessChanged(displayID: 1, level: 0.4))))
        await store.receive(\.brightness.levelChanged)
        await clock.advance(by: RemoteBrightnessFeature.debounce)
        await store.receive(\.brightness.commandFinished)
        #expect(sent.value == [.setLevel(displayID: 1, level: 0.4)])
        #expect(store.state.paywall == nil)
    }

    @Test func subscribersMovingAPlacedSpacingSliderChangeTheMac() async {
        let sent = LockIsolated<[RemoteMenuBarSpacingCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: true)) { RemoteAppFeature() } withDependencies: {
            $0.continuousClock = TestClock()
            $0.remoteConnection.sendMenuBarSpacing = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.menuBarSpacingChanged(6))))
        await store.receive(\.menuBarSpacing.spacingChanged)
        await store.send(.customize(.moduleOperated(.menuBarSpacingCommitted)))
        await store.receive(\.menuBarSpacing.commandFinished)
        #expect(sent.value == [.setSpacing(6)])
        #expect(store.state.paywall == nil)
    }

    @Test func nonSubscribersMovingAPlacedSpacingSliderChangeNothing() async {
        let sent = LockIsolated<[RemoteMenuBarSpacingCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: false)) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.sendMenuBarSpacing = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.menuBarSpacingChanged(6))))
        await store.send(.customize(.moduleOperated(.menuBarSpacingCommitted)))
        await store.settle()
        #expect(store.state.paywallFeature == .menuBarSpacing)
        #expect(store.state.menuBarSpacing.draftSpacing == nil)
        #expect(sent.value.isEmpty)
    }

    @Test func draggingWithoutPlusPresentsOnePaywallAndKeepsIt() async {
        let sent = LockIsolated<[RemoteSoundMixerCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: false)) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.sendSoundMixer = { command in sent.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40))))
        await store.settle()
        let presented = store.state.paywall
        #expect(presented != nil)
        for value in [45.0, 50, 55] {
            await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: value))))
            await store.send(.customize(.moduleOperated(.brightnessChanged(displayID: 1, level: value / 100))))
        }
        await store.settle()
        #expect(store.state.paywall == presented)
        #expect(store.state.paywallFeature == .soundMixer)
        #expect(sent.value.isEmpty)
    }

    @Test func plusLapsingMidDragKeepsTheReleaseFromChangingTheMac() async {
        let clock = TestClock()
        let mixerCommands = LockIsolated<[RemoteSoundMixerCommand]>([])
        let brightnessCommands = LockIsolated<[RemoteBrightnessCommand]>([])
        let store = TestStore(initialState: streamingSliderState(entitled: true)) { RemoteAppFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.remoteConnection.sendSoundMixer = { command in mixerCommands.withValue { $0.append(command) } }
            $0.remoteConnection.sendBrightness = { command in brightnessCommands.withValue { $0.append(command) } }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40))))
        await store.send(.customize(.moduleOperated(.brightnessChanged(displayID: 1, level: 0.4))))
        await clock.advance(by: RemoteSoundMixerFeature.debounce)
        await store.settle()
        #expect(mixerCommands.value == [.setSystemVolume(40)])
        #expect(brightnessCommands.value == [.setLevel(displayID: 1, level: 0.4)])

        await store.send(.soundMixer(.entitlementChanged(false)))
        await store.send(.brightness(.entitlementChanged(false)))
        await store.send(.customize(.moduleOperated(.volumeCommitted(target: RemoteSoundMixerFeature.systemKey))))
        await store.send(.customize(.moduleOperated(.brightnessCommitted(displayID: 1))))
        await clock.run()
        await store.settle()
        #expect(mixerCommands.value == [.setSystemVolume(40)])
        #expect(brightnessCommands.value == [.setLevel(displayID: 1, level: 0.4)])
        #expect(store.state.soundMixer.draftVolumes.isEmpty)
        #expect(store.state.brightness.draftLevels.isEmpty)
        #expect(store.state.soundMixer.activeDrags.isEmpty)
        #expect(store.state.brightness.activeDrags.isEmpty)
    }

    @Test func editModeTapsNeverReachTheOwningTab() async {
        var state = customizeState([.init(id: "mixer.system", size: .wide), .init(id: "control.builtIn.2", size: .small)])
        state.customize.isEditing = true
        state.soundMixer.isVisible = true
        state.dashboard.extraSubscriptionControlIDs = [.darkMode]
        // Exhaustive: an absorbed operation changes nothing and sends nothing.
        let store = TestStore(initialState: state) { RemoteAppFeature() }

        await store.send(.customize(.moduleOperated(.volumeChanged(target: RemoteSoundMixerFeature.systemKey, value: 40))))
        await store.send(.customize(.moduleOperated(.controlTapped(.darkMode))))
        #expect(store.state.paywall == nil)
    }

    // MARK: Plus entitlement refresh

    @Test(arguments: ["mixer.system", "mixer.app.com.apple.Music", "brightness.1", "menuBarSpacing", "ha.light.desk_lamp"])
    func selectingCustomizeWithAPlacedPlusModuleRefreshesPlusAccess(entryID: String) async {
        var state = customizeState([.init(id: "control.builtIn.2", size: .small), .init(id: entryID, size: .wide)])
        state.selectedPage = .controls
        let entitlementChecks = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteSubscription.currentEntitlement = {
                entitlementChecks.withValue { $0 += 1 }
                return .inactive
            }
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.customize))
        await store.receive(.plusAccess(.refresh))
        await store.settle()
        #expect(store.state.plusAccess.refreshGeneration == 1)
        #expect(entitlementChecks.value == 1)
    }

    @Test func selectingCustomizeWithOnlyFreeControlsDoesNotRefreshPlusAccess() async {
        var state = customizeState([.init(id: "control.builtIn.2", size: .small), .init(id: "widget.clock", size: .small)])
        state.selectedPage = .controls
        let entitlementChecks = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteSubscription.currentEntitlement = {
                entitlementChecks.withValue { $0 += 1 }
                return .inactive
            }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.customize))
        await store.settle()
        #expect(store.state.selectedPage == .customize)
        #expect(store.state.plusAccess.refreshGeneration == 0)
        #expect(entitlementChecks.value == 0)
    }

    @Test func customizeStaysAFreeTabEvenWithPlusModulesPlaced() {
        #expect(RemoteAppPage.customize.requiresPlus == false)
        let state = customizeState([.init(id: "mixer.system", size: .wide), .init(id: "brightness.1", size: .wide)])
        #expect(state.customize.containsPlusModules)
        #expect(customizeState([.init(id: "control.builtIn.2", size: .small)]).customize.containsPlusModules == false)
        #expect(customizeState([]).customize.containsPlusModules == false)
    }

    // MARK: Controls

    @Test func tappingAPlacedControlUsesTheControlsTabSendPath() async {
        let shortcut = RemoteControlID(kind: .shortcut, value: "Focus")
        var state = customizeState([.init(id: "control.shortcut.Focus", size: .small)])
        state.activeSessionID = sessionID
        state.dashboard = dashboardState([Self.descriptor(shortcut, "Focus")])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.send = { _ in try await Task.never() }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.controlTapped(shortcut))))
        await store.receive(\.dashboard.tileTapped)
        #expect(store.state.dashboard.requestsInFlight.contains(shortcut))
        // Controls are free: no paywall, whatever the entitlement.
        #expect(store.state.paywall == nil)
        await store.skipInFlightEffects()
    }

    @Test func destructiveControlsOnCustomizeAskForConfirmationFirst() async {
        let sent = LockIsolated<[RemoteActionInvocation]>([])
        var state = customizeState([.init(id: "control.builtIn.16384", size: .small)])
        state.activeSessionID = sessionID
        state.dashboard = dashboardState([Self.descriptor(.emptyTrash, "Empty Trash", destructive: true)])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.send = { invocation in
                sent.withValue { $0.append(invocation) }
                return try await Task.never()
            }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.controlTapped(.emptyTrash))))
        await store.receive(\.dashboard.tileTapped)
        #expect(store.state.dashboard.alert != nil)
        #expect(store.state.dashboard.requestsInFlight.isEmpty)
        #expect(sent.value.isEmpty)
    }

    // MARK: Leaving and hiding the page

    @Test func leavingCustomizeEndsEditMode() async {
        var state = customizeState([])
        state.customize.isEditing = true
        state.customize.isGalleryPresented = true
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.controls))
        await store.settle()
        #expect(store.state.customize.isEditing == false)
        #expect(store.state.customize.isGalleryPresented == false)
    }

    @Test func hidingCustomizeWhileShownReturnsToControlsAndEndsEditMode() async throws {
        var state = customizeState([])
        state.customize.isEditing = true
        state.path.append(.globalSettings(.init(tabConfiguration: .init())))
        let pathID = try #require(state.path.ids.last)
        var configuration = state.tabConfiguration
        configuration.setVisibility(false, for: .customize)
        let store = TestStore(initialState: state) { RemoteAppFeature() }
        store.exhaustivity = .off

        await store.send(.path(.element(id: pathID, action: .globalSettings(.delegate(.tabConfigurationChanged(configuration))))))
        await store.settle()
        #expect(store.state.selectedPage == .controls)
        #expect(store.state.customize.isEditing == false)
    }

    // MARK: Gallery

    @Test func openGalleryStreamsAndRefreshesFromLiveSnapshots() async {
        var state = customizeState([])
        state.soundMixer.selectedMacID = studio.id
        state.soundMixer.connectionState = .authenticated
        state.brightness.selectedMacID = studio.id
        state.brightness.connectionState = .authenticated
        state.dashboard = dashboardState([Self.descriptor(.darkMode, "Dark Mode", behavior: .switch)])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
            $0.remoteConnection.setMenuBarSpacingStreaming = { _ in }
            $0.remoteConnection.setSystemMonitorStreaming = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.customize(.addButtonTapped))
        await store.settle()
        #expect(store.state.soundMixer.isVisible)
        #expect(store.state.brightness.isVisible)
        #expect(store.state.menuBarSpacing.isVisible == false)
        // Menu Bar Spacing, System Status and Agent Usage are always offered, after the live items.
        let statusAndUsage = SystemMonitorMetric.allCases.filter { $0 != .battery }.map(RemoteCustomizeModuleKind.systemStatus)
            + RemoteCustomizeAgent.allCases.map(RemoteCustomizeModuleKind.agentUsage)
        #expect(store.state.customize.catalog.items.map(\.kind) == [.control(.darkMode), .systemVolume, .menuBarSpacing] + statusAndUsage)

        await store.send(.connectionEvent(.soundMixer(studio.id, mixerSnapshot)))
        await store.send(.connectionEvent(.brightness(studio.id, brightnessSnapshot)))
        await store.settle()
        #expect(store.state.customize.catalog.items.map(\.kind) == [
            .control(.darkMode), .systemVolume, .appVolume(appID: "com.apple.Music"), .brightness(displayID: 1), .menuBarSpacing,
        ] + statusAndUsage)

        await store.send(.customize(.galleryDismissed))
        await store.settle()
        #expect(store.state.soundMixer.isVisible == false)
        #expect(store.state.brightness.isVisible == false)
        #expect(store.state.menuBarSpacing.isVisible == false)
    }
}

private extension TestStore {
    /// Lets effect-delivered actions (and the effects they start) apply to `store.state`.
    /// With exhaustivity off, `finish()` alone leaves received actions unapplied until the next `send`.
    func settle() async {
        for _ in 0..<5 {
            await skipReceivedActions(strict: false)
            await finish()
        }
        await skipReceivedActions(strict: false)
    }
}
