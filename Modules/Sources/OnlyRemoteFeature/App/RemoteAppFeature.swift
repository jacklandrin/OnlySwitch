import ComposableArchitecture
import Foundation

enum RemoteAppPage: Hashable, Sendable, CaseIterable {
    case customize
    case controls
    case trackpad
    case systemMonitor
    case soundMixer
    case brightness
    case menuBarSpacing
    case screenshots
    case codexUsage
    case claudeUsage
    case aphrodite
}

@Reducer
struct RemoteAppFeature {
    @ObservableState
    struct State: Equatable {
        var path = StackState<Path.State>()
        var requiredGlobalSettings: GlobalSettingsFeature.State?
        @Presents var controlsConfiguration: SettingsFeature.State?
        @Presents var monitorConfiguration: RemoteSystemMonitorConfigurationFeature.State?
        @Presents var paywall: RemotePaywallFeature.State?
        /// What the presented paywall describes.
        var paywallFeature: RemotePlusFeature = .all
        var pairedMacs: IdentifiedArrayOf<PairedMac> = []
        var selectedMacID: UUID?
        var dashboard = DashboardFeature.State()
        var customize = RemoteCustomizeFeature.State()
        /// Source Mac of a quota paywall waiting for the gallery’s actual dismissal.
        var pendingCustomizePaywallMacID: UUID?
        var pendingCustomizeSeed: CustomizeSeed?
        var selectedPage: RemoteAppPage = .controls
        /// Whether the right-edge page tab bar is currently slid into view.
        var isPageTabBarRevealed = false
        /// Whether an iPad pointer is over the tab bar or its edge strip; the bar stays open while it is.
        var isPointerOverPageTabBar = false
        /// Direction of the latest page change; drives the vertical page transition.
        var pageTransitionDirection: RemotePageTransitionDirection = .forward
        @Shared(.appStorage("onlyremoteDidShowRightTabBarHint")) var didShowRightTabBarHint = false
        @Shared(.appStorage("onlyremoteDidDismissCustomizeEditingHint")) var didDismissCustomizeEditingHint = false
        var tabConfiguration: RemoteTabConfiguration
        var trackpad = RemoteTrackpadFeature.State()
        var systemMonitor = RemoteSystemMonitorFeature.State()
        var soundMixer = RemoteSoundMixerFeature.State()
        var brightness = RemoteBrightnessFeature.State()
        var menuBarSpacing = RemoteMenuBarSpacingFeature.State()
        var screenshots = RemoteScreenshotsFeature.State()
        var codexUsage = RemoteCodexUsageFeature.State()
        var claudeUsage = RemoteClaudeUsageFeature.State()
        var aphrodite = RemoteAphroditeFeature.State()
        var plusAccess = RemotePlusAccessFeature.State()
        var skywalk = RemoteSkywalkFeature.State()
        var systemMonitorLayoutGeneration: UInt64 = 0
        var connectedMacIDs: Set<UUID> = []
        var activeSessionID: UUID?
        var pairAdoptionGeneration: UInt64 = 0
        var connectionEventRevision: UInt64 = 0
        var metadataRefreshGeneration: UInt64 = 0
        var hasCompletedInitialSetup: Bool
        var isLoading = false
        var loadGeneration: UInt64 = 0
        var isForegrounded = true
        var isKeepingScreenAwake = RemoteIdleTimerClient.preferenceSeed()
        var lifecycleGeneration: UInt64 = 0
        let persistenceWriterID: UUID
        var nextPersistenceSequence: UInt64 = 0
        var pendingPersistenceIntent: RemoteAppPersistenceIntent?
        var isPersisting = false
        var rootIssue: RootIssue?

        /// Shows the one-time "tabs moved to the right" hint until the bar is revealed or the hint is dismissed.
        var showsPageTabBarHint: Bool {
            didShowRightTabBarHint == false && isPageTabBarRevealed == false && hasCompletedInitialSetup
                && showsCustomizeEditingHint == false
                && (selectedPage != .customize || customize.isEditing == false)
        }

        init(
            hasCompletedInitialSetup: Bool,
            tabConfiguration: RemoteTabConfiguration = RemoteTabPreferencesClient.preferenceSeed(),
            persistenceWriterID: UUID = UUID()
        ) {
            self.hasCompletedInitialSetup = hasCompletedInitialSetup
            self.tabConfiguration = tabConfiguration
            self.persistenceWriterID = persistenceWriterID
            selectedPage = tabConfiguration.visiblePages.first ?? .controls
            if hasCompletedInitialSetup == false {
                requiredGlobalSettings = .init(isSetupRequired: true, tabConfiguration: tabConfiguration)
            }
        }

        var requiresSetup: Bool { requiredGlobalSettings != nil }
    }

    struct LaunchResponse: Equatable, Sendable {
        let pairedMacs: [PairedMac]
        let selectedMacID: UUID?
        let connectionSnapshot: RemoteConnectionSnapshot

        init(
            pairedMacs: [PairedMac],
            selectedMacID: UUID?,
            connectionSnapshot: RemoteConnectionSnapshot = .init()
        ) {
            self.pairedMacs = pairedMacs
            self.selectedMacID = selectedMacID
            self.connectionSnapshot = connectionSnapshot
        }
    }

    enum LaunchResult: Equatable, Sendable {
        case success(LaunchResponse)
        case failure
    }

    enum PersistenceResult: Equatable, Sendable {
        case success
        case failure
    }

    enum RemoteSystemMonitorLayoutLoadResult: Equatable, Sendable {
        case success(MacSystemMonitorLayout?)
        case failure
    }

    enum RootIssue: Equatable, Sendable {
        case loadFailed
        case persistenceFailed

        var title: LocalizedStringResource {
            switch self {
            case .loadFailed: "Couldn’t Load Macs"
            case .persistenceFailed: "Changes Not Saved"
            }
        }

        var message: LocalizedStringResource {
            switch self {
            case .loadFailed: "OnlySwitch couldn’t load saved Macs. Your current screen was kept."
            case .persistenceFailed: "OnlySwitch couldn’t save the selected Mac and setup state."
            }
        }
    }

    enum Action: Equatable {
        case task
        case launchResponse(UInt64, LaunchResult)
        case connectionSnapshotLoaded(RemoteConnectionSnapshot)
        case connectionEvent(RemoteConnectionEvent)
        case pairAdoptionResponse(UInt64, UInt64, UUID, RemotePairAdoptionResult)
        case pairedMetadataRefreshed(UInt64, [PairedMac])
        case persistenceResponse(RemoteAppPersistenceIntent, PersistenceResult)
        case systemMonitorLayoutLoaded(UInt64, UUID, RemoteSystemMonitorLayoutLoadResult)
        case retryTapped
        case globalSettingsButtonTapped
        case controlsConfigurationButtonTapped
        case macSelected(UUID)
        case scenePhaseChanged(Bool)
        case lifecycleResponse(UInt64)
        case pageSelected(RemoteAppPage)
        case pageTabBarRevealChanged(Bool)
        case pageTabBarItemTapped(RemoteAppPage)
        case pageTabBarScrubBegan
        case pageTabBarScrubEnded
        case pageTabBarEdgeHovered
        case pageTabBarPointerHoverChanged(Bool)
        case pageTabBarHintDismissed
        case customizeEditingHintDismissed
        case membershipTapped
        case dashboard(DashboardFeature.Action)
        case customize(RemoteCustomizeFeature.Action)
        case customizeGalleryDidDismiss
        case trackpad(RemoteTrackpadFeature.Action)
        case systemMonitor(RemoteSystemMonitorFeature.Action)
        case soundMixer(RemoteSoundMixerFeature.Action)
        case brightness(RemoteBrightnessFeature.Action)
        case menuBarSpacing(RemoteMenuBarSpacingFeature.Action)
        case screenshots(RemoteScreenshotsFeature.Action)
        case codexUsage(RemoteCodexUsageFeature.Action)
        case claudeUsage(RemoteClaudeUsageFeature.Action)
        case aphrodite(RemoteAphroditeFeature.Action)
        case plusAccess(RemotePlusAccessFeature.Action)
        case skywalk(RemoteSkywalkFeature.Action)
        case requiredGlobalSettings(GlobalSettingsFeature.Action)
        case controlsConfiguration(PresentationAction<SettingsFeature.Action>)
        case monitorConfiguration(PresentationAction<RemoteSystemMonitorConfigurationFeature.Action>)
        case paywall(PresentationAction<RemotePaywallFeature.Action>)
        case path(StackActionOf<Path>)
    }
    @Reducer
    enum Path {
        case globalSettings(GlobalSettingsFeature)
        case controlsConfiguration(SettingsFeature)
        case monitorConfiguration(RemoteSystemMonitorConfigurationFeature)
    }

    @Dependency(\.remoteConnection) var connection
    @Dependency(\.remotePersistence) var persistence
    @Dependency(\.remoteIdleTimer) var idleTimer
    @Dependency(\.continuousClock) var clock
    enum CancelID { case load, lifecycle, connectionEvents, metadataRefresh, pageTabBarAutoHide }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            let before = ScreenshotsContext(state)
            state.customize.isEntitled = state.plusAccess.canAccess
            let effect = deferCustomizeSeed(action, state: &state)
                ? Effect<Action>.none : core.reduce(into: &state, action: action)
            state.customize.isEntitled = state.plusAccess.canAccess
            let seedEffect = releaseCustomizeSeed(&state)
            refreshCustomizeCatalog(&state)
            syncMonitorConfiguration(&state)
            return .merge(
                effect,
                seedEffect,
                syncScreenshotsContext(from: before, after: action, state: state),
                cancelStaleMenuBarSpacing(from: before, state: state),
                syncSkywalk(from: before, state: state),
                syncCustomizeSelection(state)
            )
        }
    }

    @ReducerBuilder<State, Action>
    private var core: some ReducerOf<Self> {
        Scope(state: \.dashboard, action: \.dashboard) { DashboardFeature() }
        Scope(state: \.customize, action: \.customize) { RemoteCustomizeFeature() }
        Scope(state: \.trackpad, action: \.trackpad) { RemoteTrackpadFeature() }
        Scope(state: \.systemMonitor, action: \.systemMonitor) { RemoteSystemMonitorFeature() }
        Scope(state: \.soundMixer, action: \.soundMixer) { RemoteSoundMixerFeature() }
        Scope(state: \.brightness, action: \.brightness) { RemoteBrightnessFeature() }
        Scope(state: \.menuBarSpacing, action: \.menuBarSpacing) { RemoteMenuBarSpacingFeature() }
        Scope(state: \.screenshots, action: \.screenshots) { RemoteScreenshotsFeature() }
        Scope(state: \.codexUsage, action: \.codexUsage) { RemoteCodexUsageFeature() }
        Scope(state: \.claudeUsage, action: \.claudeUsage) { RemoteClaudeUsageFeature() }
        Scope(state: \.aphrodite, action: \.aphrodite) { RemoteAphroditeFeature() }
        Scope(state: \.plusAccess, action: \.plusAccess) { RemotePlusAccessFeature() }
        Scope(state: \.skywalk, action: \.skywalk) { RemoteSkywalkFeature() }
        Reduce { state, action in
            switch action {
            case .task:
                return reduceTask(&state)

            case let .launchResponse(generation, .failure):
                guard generation == state.loadGeneration else { return .none }
                state.isLoading = false
                state.rootIssue = .loadFailed
                return .none

            case let .launchResponse(generation, .success(response)):
                return reduceLaunchResponse(&state, generation: generation, response: response)

            case let .connectionSnapshotLoaded(snapshot):
                return reduceConnectionSnapshotLoaded(&state, snapshot: snapshot)

            case let .connectionEvent(event):
                return reduceConnectionEvent(&state, event: event)

            case let .pairAdoptionResponse(generation, eventRevision, id, result):
                return reducePairAdoptionResponse(&state, generation: generation, eventRevision: eventRevision, id: id, result: result)

            case let .pairedMetadataRefreshed(generation, macs):
                return reducePairedMetadataRefreshed(&state, generation: generation, macs: macs)

            case let .systemMonitorLayoutLoaded(generation, macID, result):
                return reduceSystemMonitorLayoutLoaded(&state, generation: generation, macID: macID, result: result)

            case let .persistenceResponse(intent, .success):
                guard state.pendingPersistenceIntent == intent else { return .none }
                state.pendingPersistenceIntent = nil
                state.isPersisting = false
                if state.rootIssue == .persistenceFailed { state.rootIssue = nil }
                return .none

            case let .persistenceResponse(intent, .failure):
                guard state.pendingPersistenceIntent == intent else { return .none }
                state.isPersisting = false
                state.rootIssue = .persistenceFailed
                return .none

            case .retryTapped:
                return reduceRetryTapped(&state)

            case .globalSettingsButtonTapped:
                return reduceGlobalSettingsButtonTapped(&state)

            case .controlsConfigurationButtonTapped:
                return reduceControlsConfigurationButtonTapped(&state)

            case let .macSelected(id):
                guard let mac = state.pairedMacs[id: id] else { return .none }
                return select(mac, state: &state)

            case let .scenePhaseChanged(foregrounded):
                return reduceScenePhaseChanged(&state, foregrounded: foregrounded)

            case let .lifecycleResponse(generation):
                guard generation == state.lifecycleGeneration else { return .none }
                return .none

            case let .pageSelected(page):
                return reducePageSelected(&state, page: page)

            case let .pageTabBarRevealChanged(isRevealed):
                reducePageTabBarRevealChanged(&state, isRevealed: isRevealed)
                return .cancel(id: CancelID.pageTabBarAutoHide)

            case let .pageTabBarItemTapped(page):
                // The bar stays open after a tap; a tap also cancels a pending post-scrub auto-hide.
                return .merge(.cancel(id: CancelID.pageTabBarAutoHide), reducePageSelected(&state, page: page))

            case .pageTabBarScrubBegan:
                return .cancel(id: CancelID.pageTabBarAutoHide)

            case .pageTabBarEdgeHovered:
                return reducePageTabBarEdgeHovered(&state)

            case let .pageTabBarPointerHoverChanged(isHovering):
                return reducePageTabBarPointerHoverChanged(&state, isHovering: isHovering)

            case .pageTabBarScrubEnded:
                return reducePageTabBarScrubEnded(&state)

            case .customizeEditingHintDismissed:
                state.$didDismissCustomizeEditingHint.withLock { $0 = true }
                return .none

            case .pageTabBarHintDismissed:
                state.$didShowRightTabBarHint.withLock { $0 = true }
                return .none

            case let .paywall(.presented(.restoreResponse(.success(entitlement)))),
                 let .paywall(.presented(.purchaseResponse(.success(.purchased(entitlement))))):
                return .send(.plusAccess(.entitlementUpdated(entitlement)))

            case .plusAccess(.entitlementResponse), .plusAccess(.entitlementUpdated),
                 .plusAccess(.entitlementExpired), .plusAccess(.debugBypassChanged):
                return reducePlusAccessEntitlementChanged(&state)

            case .membershipTapped:
                return presentPaywall(.all, state: &state)

            case .dashboard(.delegate(.openSettings)):
                return .send(.controlsConfigurationButtonTapped)

            case .systemMonitor(.delegate(.openConfiguration)):
                guard let selectedMacID = state.selectedMacID else { return .none }
                let layout = state.systemMonitor.layout ?? .default(macID: selectedMacID)
                state.monitorConfiguration = .init(layout: layout, offersBattery: state.systemMonitor.offersBattery)
                return .none

            case .systemMonitor(.connectionEvent(.systemMonitor)) where state.selectedPage == .customize:
                // The open gallery needs only one snapshot; the stream continues only for placed modules.
                return systemMonitorVisibility(state: state)

            case let .dashboard(.delegate(.selectedMac(mac))):
                return select(mac, state: &state)

            case .dashboard(.task):
                return reduceDashboardTask(&state)

            case let .requiredGlobalSettings(.delegate(.tabConfigurationChanged(configuration))),
                 let .path(.element(_, action: .globalSettings(.delegate(.tabConfigurationChanged(configuration))))):
                return reduceTabConfigurationChanged(&state, configuration: configuration)

            case let .requiredGlobalSettings(.delegate(.paired(mac))):
                state.requiredGlobalSettings = nil
                state.hasCompletedInitialSetup = true
                return paired(mac, state: &state)

            case .requiredGlobalSettings(.delegate(.openMembership)):
                return presentPaywall(.all, state: &state)

            case let .requiredGlobalSettings(.keepScreenAwakeToggled(isEnabled)):
                state.isKeepingScreenAwake = isEnabled
                let keepScreenAwake = state.isForegrounded && isEnabled
                return .run { [idleTimer] _ in
                    await idleTimer.setIdleTimerDisabled(keepScreenAwake)
                }

            case let .path(.element(_, action: .globalSettings(.delegate(.paired(mac))))):
                state.hasCompletedInitialSetup = true
                return paired(mac, state: &state)

            case .path(.element(_, action: .globalSettings(.delegate(.openMembership)))):
                return presentPaywall(.all, state: &state)

            case let .path(.element(_, action: .globalSettings(.keepScreenAwakeToggled(isEnabled)))):
                state.isKeepingScreenAwake = isEnabled
                let keepScreenAwake = state.isForegrounded && isEnabled
                return .run { [idleTimer] _ in
                    await idleTimer.setIdleTimerDisabled(keepScreenAwake)
                }

            case let .path(.element(_, action: .globalSettings(.delegate(.selectedMacChanged(mac))))):
                return select(mac, state: &state)

            case let .path(.element(_, action: .globalSettings(.delegate(.endpointChanged(id, endpoint))))):
                guard state.pairedMacs[id: id] != nil else { return .none }
                state.pairedMacs[id: id]?.tailscaleEndpoint = endpoint
                invalidateMetadataRefresh(state: &state)
                syncSettingsState(&state)
                guard state.selectedMacID == id else { return .cancel(id: CancelID.metadataRefresh) }
                return .merge(
                    .cancel(id: CancelID.metadataRefresh),
                    .run { [connection] _ in await connection.refreshTailscaleEndpoint(id, endpoint) }
                )

            case let .path(.element(_, action: .controlsConfiguration(.delegate(.layoutChanged(layout))))):
                guard state.dashboard.isActive else { return .none }
                return .send(.dashboard(.layoutChanged(layout)))

            case let .controlsConfiguration(.presented(.delegate(.layoutChanged(layout)))):
                guard state.dashboard.isActive else { return .none }
                return .send(.dashboard(.layoutChanged(layout)))

            case let .monitorConfiguration(.presented(.delegate(.layoutChanged(layout)))):
                guard state.selectedMacID == layout.macID else { return .none }
                state.systemMonitor.layout = layout
                return .none

            case let .path(.element(_, action: .globalSettings(.delegate(.macForgotten(id))))):
                state.pairedMacs.remove(id: id)
                state.connectedMacIDs.remove(id)
                invalidateMetadataRefresh(state: &state)
                syncSettingsState(&state)
                return .cancel(id: CancelID.metadataRefresh)

            case .path(.element(_, action: .globalSettings(.delegate(.allMacsRemoved)))):
                return reduceGlobalSettingsAllMacsRemoved(&state)

            // Kept for restoring older navigation stacks that may still emit these delegates.
            case let .path(.element(_, action: .controlsConfiguration(.delegate(.paired(mac))))):
                state.hasCompletedInitialSetup = true
                return paired(mac, state: &state)

            case let .path(.element(_, action: .controlsConfiguration(.delegate(.selectedMacChanged(mac))))):
                return select(mac, state: &state)

            case let .path(.element(_, action: .controlsConfiguration(.delegate(.macForgotten(id))))):
                state.pairedMacs.remove(id: id)
                state.connectedMacIDs.remove(id)
                invalidateMetadataRefresh(state: &state)
                syncSettingsState(&state)
                return .cancel(id: CancelID.metadataRefresh)

            case .path(.element(_, action: .controlsConfiguration(.delegate(.allMacsRemoved)))):
                return reduceControlsConfigurationAllMacsRemoved(&state)

            case let .path(.element(_, action: .monitorConfiguration(.delegate(.layoutChanged(layout))))):
                guard state.selectedMacID == layout.macID else { return .none }
                state.systemMonitor.layout = layout
                return .none

            case .customizeGalleryDidDismiss:
                return reduceCustomizeGalleryDidDismiss(&state)

            case let .customize(action):
                return reduceCustomize(&state, action: action)

            case .soundMixer(.delegate(.plusRequired)):
                return presentPaywall(.soundMixer, state: &state)
            case .brightness(.delegate(.plusRequired)):
                return presentPaywall(.brightness, state: &state)
            case .menuBarSpacing(.delegate(.plusRequired)):
                return presentPaywall(.menuBarSpacing, state: &state)
            case .screenshots(.delegate(.plusRequired)):
                return presentPaywall(.screenshots, state: &state)
            case .aphrodite(.delegate(.plusRequired)):
                return presentPaywall(.aphrodite, state: &state)
            case .skywalk(.delegate(.plusRequired)):
                return presentPaywall(.skywalkMicrophone, state: &state)
            case let .path(.element(_, action: .globalSettings(.delegate(.skywalkButtonToggled(isOn))))):
                return .send(.skywalk(.toggleChanged(isOn)))

            case .dashboard, .trackpad, .systemMonitor, .soundMixer, .brightness, .menuBarSpacing, .screenshots, .codexUsage, .claudeUsage, .aphrodite, .plusAccess, .skywalk, .requiredGlobalSettings,
                 .controlsConfiguration, .monitorConfiguration, .paywall, .path:
                return .none
            }
        }
        .ifLet(\.requiredGlobalSettings, action: \.requiredGlobalSettings) { GlobalSettingsFeature() }
        .ifLet(\.$controlsConfiguration, action: \.controlsConfiguration) { SettingsFeature() }
        .ifLet(\.$monitorConfiguration, action: \.monitorConfiguration) { RemoteSystemMonitorConfigurationFeature() }
        .ifLet(\.$paywall, action: \.paywall) { RemotePaywallFeature() }
        .forEach(\.path, action: \.path)
    }
}

extension RemoteAppFeature.Path.State: Equatable {}
extension RemoteAppFeature.Path.Action: Equatable {}
