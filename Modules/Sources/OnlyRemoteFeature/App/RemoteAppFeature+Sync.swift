import ComposableArchitecture
import Foundation

extension RemoteAppFeature {
    func syncSettingsState(_ state: inout State) {
        let statuses = connectionStatuses(state)
        let pairedMacs = state.pairedMacs
        let selectedMacID = state.selectedMacID
        if var controlsConfiguration = state.controlsConfiguration {
            controlsConfiguration.pairedMacs = pairedMacs
            controlsConfiguration.selectedMacID = selectedMacID
            controlsConfiguration.connectionStatuses = statuses
            state.controlsConfiguration = controlsConfiguration
        }
        for id in state.path.ids {
            switch state.path[id: id] {
            case var .globalSettings(settings):
                settings.pairedMacs = state.pairedMacs
                settings.selectedMacID = state.selectedMacID
                settings.connectionStatuses = statuses
                if let macID = settings.management?.mac.id, let mac = pairedMacs[id: macID] {
                    settings.management?.mac = mac
                    if let status = statuses[macID] {
                        settings.management?.connectionStatus = status
                    }
                }
                state.path[id: id] = .globalSettings(settings)
            case var .controlsConfiguration(settings):
                settings.pairedMacs = state.pairedMacs
                settings.selectedMacID = state.selectedMacID
                settings.connectionStatuses = statuses
                state.path[id: id] = .controlsConfiguration(settings)
            case .monitorConfiguration, nil:
                continue
            }
        }
        syncTrackpadState(&state)
        syncSystemMonitorState(&state)
        syncSoundMixerState(&state)
        syncBrightnessState(&state)
        syncMenuBarSpacingState(&state)
        syncHomeAssistantState(&state)
        guard state.dashboard.isActive else { return }
        syncDashboardState(&state)
    }

    func syncDashboardState(_ state: inout State) {
        let selectedID = state.selectedMacID
        let changedSelection = state.dashboard.selectedMacID != selectedID
        state.dashboard.pairedMacs = state.pairedMacs
        state.dashboard.selectedMacID = selectedID
        if changedSelection {
            state.dashboard.selectionGeneration &+= 1
            state.dashboard.descriptors = []
            state.dashboard.catalogRevision = 0
            state.dashboard.statuses = [:]
            state.dashboard.orderedSelectedIDs = []
            state.dashboard.requestsInFlight = []
            state.dashboard.requestIDs = [:]
            state.dashboard.actionFailures = [:]
            state.dashboard.retryInvocations = [:]
            state.dashboard.activeSessionID = nil
            state.dashboard.awaitingInitialCatalog = false
            state.dashboard.pendingCatalogRevision = nil
            state.dashboard.hasAcceptedLiveCatalog = false
            state.dashboard.liveStatusControlIDs = []
            state.dashboard.alert = nil
        }
        if let id = selectedID {
            if state.pairedMacs[id: id]?.requiresPairing == true {
                state.dashboard.connectionState = .revoked
            } else if state.connectedMacIDs.contains(id) {
                state.dashboard.connectionState = .authenticated
                state.dashboard.activeSessionID = state.activeSessionID
            } else if state.dashboard.connectionState != .connecting {
                state.dashboard.connectionState = .offline(nil)
                state.dashboard.activeSessionID = nil
            }
        } else {
            state.dashboard.connectionState = .idle
            state.dashboard.activeSessionID = nil
        }
    }

    /// An open configuration sheet learns about the battery from the first snapshot and keeps it if the Mac goes offline.
    func syncMonitorConfiguration(_ state: inout State) {
        guard let configuration = state.monitorConfiguration,
              configuration.layout.macID == state.systemMonitor.selectedMacID,
              state.systemMonitor.snapshot != nil else { return }
        let offersBattery = state.systemMonitor.offersBattery
        if configuration.offersBattery != offersBattery { state.monitorConfiguration?.offersBattery = offersBattery }
    }

    private func syncSystemMonitorState(_ state: inout State) {
        let selectedID = state.selectedMacID
        if state.systemMonitor.selectedMacID != selectedID {
            state.systemMonitor.selectedMacID = selectedID
            state.systemMonitor.snapshot = nil
            state.systemMonitor.history = .init()
            state.systemMonitor.expandedMetrics = []
            state.systemMonitor.availabilityMessage = nil
            state.systemMonitor.isStreaming = false
            state.systemMonitor.layout = selectedID.map { .default(macID: $0) }
        }
        guard let selectedID else {
            state.systemMonitor.connectionState = .idle
            return
        }
        if state.pairedMacs[id: selectedID]?.requiresPairing == true {
            state.systemMonitor.connectionState = .revoked
        } else if state.connectedMacIDs.contains(selectedID) {
            state.systemMonitor.connectionState = .authenticated
        } else if state.systemMonitor.connectionState != .connecting {
            state.systemMonitor.connectionState = .offline(nil)
        }
    }

    func forwardToDashboard(
        _ event: RemoteConnectionEvent,
        alongside effect: Effect<Action> = .none,
        state: State
    ) -> Effect<Action> {
        var effects = [effect]
        if state.dashboard.isActive {
            effects.append(.send(.dashboard(.connectionEvent(event))))
        }
        if state.trackpad.isVisible {
            effects.append(.send(.trackpad(.connectionEvent(event))))
        }
        if state.systemMonitor.isVisible {
            effects.append(.send(.systemMonitor(.connectionEvent(event))))
        }
        if state.soundMixer.isVisible {
            effects.append(.send(.soundMixer(.connectionEvent(event))))
        }
        if state.brightness.isVisible {
            effects.append(.send(.brightness(.connectionEvent(event))))
        }
        if state.menuBarSpacing.isVisible {
            effects.append(.send(.menuBarSpacing(.connectionEvent(event))))
        }
        if state.homeAssistant.needsConnectionEvents {
            effects.append(.send(.homeAssistant(.connectionEvent(event))))
        }
        if state.screenshots.isVisible {
            effects.append(.send(.screenshots(.connectionEvent(event))))
        }
        return .merge(effects)
    }

    func systemMonitorShouldBeVisible(_ state: State) -> Bool {
        guard state.isForegrounded else { return false }
        if state.selectedPage == .systemMonitor { return true }
        guard state.selectedPage == .customize else { return false }
        // Only a snapshot tells whether this Mac has a battery to offer in the gallery.
        let galleryNeedsSnapshot = state.customize.isGalleryPresented && state.systemMonitor.snapshot == nil
        return state.customize.demandsSystemMonitor || galleryNeedsSnapshot
    }

    func codexUsageShouldBeVisible(_ state: State) -> Bool {
        state.isForegrounded && (state.selectedPage == .codexUsage
            || (state.selectedPage == .customize && state.customize.demandsCodexUsage))
    }

    func claudeUsageShouldBeVisible(_ state: State) -> Bool {
        state.isForegrounded && (state.selectedPage == .claudeUsage
            || (state.selectedPage == .customize && state.customize.demandsClaudeUsage))
    }

    /// For changes in Customize's placed modules. Page and scene changes send unconditionally instead
    /// (`reducePageSelected`, `reduceScenePhaseChanged`), which re-fetches or re-streams on every show,
    /// except that a page change keeps a child that stays visible as it is (`pageVisibility`).
    func systemMonitorVisibility(state: State) -> Effect<Action> {
        let isVisible = systemMonitorShouldBeVisible(state)
        guard state.systemMonitor.isVisible != isVisible else { return .none }
        return .send(.systemMonitor(.visibilityChanged(isVisible)))
    }

    func codexUsageVisibility(state: State) -> Effect<Action> {
        let isVisible = codexUsageShouldBeVisible(state)
        guard state.codexUsage.isVisible != isVisible else { return .none }
        return .send(.codexUsage(.visibilityChanged(isVisible)))
    }

    func claudeUsageVisibility(state: State) -> Effect<Action> {
        let isVisible = claudeUsageShouldBeVisible(state)
        guard state.claudeUsage.isVisible != isVisible else { return .none }
        return .send(.claudeUsage(.visibilityChanged(isVisible)))
    }

    func trackpadVisibility(state: State) -> Effect<Action> {
        let isVisible = state.isForegrounded && state.selectedPage == .trackpad
        guard state.trackpad.isVisible != isVisible else { return .none }
        return .send(.trackpad(.visibilityChanged(isVisible)))
    }

    private func syncTrackpadState(_ state: inout State) {
        let selectedID = state.selectedMacID
        state.trackpad.isEntitled = state.plusAccess.canAccess
        if state.trackpad.selectedMacID != selectedID {
            state.trackpad.selectedMacID = selectedID
            state.trackpad.status = nil
            state.trackpad.availabilityMessage = nil
            state.trackpad.queue.removeAll()
            state.trackpad.isSending = false
            state.trackpad.isFlushScheduled = false
            state.trackpad.heldButton = nil
            state.trackpad.scrollVelocity = .zero
            state.trackpad.isMomentumActive = false
        }
        guard let selectedID else {
            state.trackpad.connectionState = .idle
            return
        }
        if state.pairedMacs[id: selectedID]?.requiresPairing == true {
            state.trackpad.connectionState = .revoked
        } else if state.connectedMacIDs.contains(selectedID) {
            state.trackpad.connectionState = .authenticated
        } else if state.trackpad.connectionState != .connecting {
            state.trackpad.connectionState = .offline(nil)
        }
    }

    func soundMixerVisibility(state: State) -> Effect<Action> {
        let isShown = state.selectedPage == .soundMixer
            || (state.selectedPage == .customize && state.customize.demandsSoundMixer)
        let isVisible = state.isForegrounded && isShown
        guard state.soundMixer.isVisible != isVisible else { return .none }
        return .send(.soundMixer(.visibilityChanged(isVisible)))
    }

    private func syncSoundMixerState(_ state: inout State) {
        let selectedID = state.selectedMacID
        if state.soundMixer.selectedMacID != selectedID {
            state.soundMixer.selectedMacID = selectedID
            state.soundMixer.snapshot = nil
            state.soundMixer.expandedAppIDs = []
            state.soundMixer.draftVolumes = [:]
            state.soundMixer.draftGains = [:]
            state.soundMixer.activeDrags = []
            state.soundMixer.availabilityMessage = nil
            state.soundMixer.commandError = nil
            state.soundMixer.isStreamRequested = false
            state.soundMixer.isStreaming = false
        }
        guard let selectedID else {
            state.soundMixer.connectionState = .idle
            return
        }
        if state.pairedMacs[id: selectedID]?.requiresPairing == true {
            state.soundMixer.connectionState = .revoked
        } else if state.connectedMacIDs.contains(selectedID) {
            state.soundMixer.connectionState = .authenticated
        } else if state.soundMixer.connectionState != .connecting {
            state.soundMixer.connectionState = .offline(nil)
        }
    }

    func brightnessVisibility(state: State) -> Effect<Action> {
        let isShown = state.selectedPage == .brightness
            || (state.selectedPage == .customize && state.customize.demandsBrightness)
        let isVisible = state.isForegrounded && isShown
        guard state.brightness.isVisible != isVisible else { return .none }
        return .send(.brightness(.visibilityChanged(isVisible)))
    }

    private func syncBrightnessState(_ state: inout State) {
        let selectedID = state.selectedMacID
        if state.brightness.selectedMacID != selectedID {
            state.brightness.selectedMacID = selectedID
            state.brightness.snapshot = nil
            state.brightness.draftLevels = [:]
            state.brightness.activeDrags = []
            state.brightness.availabilityMessage = nil
            state.brightness.commandError = nil
            state.brightness.isStreamRequested = false
            state.brightness.isStreaming = false
        }
        guard let selectedID else {
            state.brightness.connectionState = .idle
            return
        }
        if state.pairedMacs[id: selectedID]?.requiresPairing == true {
            state.brightness.connectionState = .revoked
        } else if state.connectedMacIDs.contains(selectedID) {
            state.brightness.connectionState = .authenticated
        } else if state.brightness.connectionState != .connecting {
            state.brightness.connectionState = .offline(nil)
        }
    }

    func menuBarSpacingVisibility(state: State) -> Effect<Action> {
        let isShown = state.selectedPage == .menuBarSpacing
            || (state.selectedPage == .customize && state.customize.demandsMenuBarSpacing)
        let isVisible = state.isForegrounded && isShown
        guard state.menuBarSpacing.isVisible != isVisible else { return .none }
        return .send(.menuBarSpacing(.visibilityChanged(isVisible)))
    }

    private func syncMenuBarSpacingState(_ state: inout State) {
        let selectedID = state.selectedMacID
        if state.menuBarSpacing.selectedMacID != selectedID {
            state.menuBarSpacing.selectedMacID = selectedID
            state.menuBarSpacing.clearLiveData()
        }
        guard let selectedID else {
            state.menuBarSpacing.connectionState = .idle
            return
        }
        if state.pairedMacs[id: selectedID]?.requiresPairing == true {
            state.menuBarSpacing.connectionState = .revoked
        } else if state.connectedMacIDs.contains(selectedID) {
            state.menuBarSpacing.connectionState = .authenticated
        } else if state.menuBarSpacing.connectionState != .connecting {
            state.menuBarSpacing.connectionState = .offline(nil)
        }
    }

    /// Commands carry no Mac: one that waits for its debounce would reach the newly selected Mac.
    func cancelStaleMenuBarSpacing(from before: ScreenshotsContext, state: State) -> Effect<Action> {
        guard state.selectedMacID != before.macID else { return .none }
        return RemoteMenuBarSpacingFeature.cancelPendingCommands.map(Action.menuBarSpacing)
    }

    func screenshotsVisibility(state: State) -> Effect<Action> {
        let isVisible = state.isForegrounded && state.selectedPage == .screenshots
        guard state.screenshots.isVisible != isVisible else { return .none }
        return .send(.screenshots(.visibilityChanged(isVisible)))
    }

    /// The root's view of the selected Mac, compared before and after each action.
    struct ScreenshotsContext: Equatable {
        let macID: UUID?
        let isConnected: Bool
        let requiresPairing: Bool

        init(_ state: State) {
            macID = state.selectedMacID
            isConnected = state.selectedMacID.map(state.connectedMacIDs.contains) ?? false
            requiresPairing = state.selectedMacID.flatMap { state.pairedMacs[id: $0]?.requiresPairing } ?? false
        }
    }

    /// Screenshots' counterpart of `syncBrightnessState`. It runs whenever an action changed the
    /// selected Mac or its connection/pairing state (where `syncSettingsState` re-syncs Brightness),
    /// and goes through `.contextChanged` instead of mutating child state, so the child cancels its
    /// own in-flight stream, thumbnail, image and delete work. Same state rules as Brightness.
    func syncScreenshotsContext(from before: ScreenshotsContext, after action: Action, state: State) -> Effect<Action> {
        let context = ScreenshotsContext(state)
        guard context != before else { return .none }
        let child = state.screenshots
        guard let macID = context.macID else {
            guard child.selectedMacID != nil || child.connectionState != .idle else { return .none }
            return .send(.screenshots(.contextChanged(macID: nil, connectionState: .idle)))
        }
        let connectionState: DashboardFeature.ConnectionState
        if context.requiresPairing {
            connectionState = .revoked
        } else if context.isConnected {
            connectionState = .authenticated
        } else {
            connectionState = .offline(nil)
        }
        if child.selectedMacID == macID {
            // A visible child received this Mac's event itself and keeps its own state.
            if case let .connectionEvent(event) = action, child.isVisible, event.connectionMacID == macID { return .none }
            switch (child.connectionState, connectionState) {
            case (.revoked, .revoked), (.authenticated, .authenticated), (.connecting, .offline), (.offline, .offline):
                return .none
            default:
                break
            }
        }
        return .send(.screenshots(.contextChanged(macID: macID, connectionState: connectionState)))
    }

    func loadSystemMonitorLayout(for macID: UUID, state: inout State) -> Effect<Action> {
        state.systemMonitorLayoutGeneration &+= 1
        let generation = state.systemMonitorLayoutGeneration
        state.systemMonitor.layout = .default(macID: macID)
        return .run { [persistence] send in
            do {
                let layout = try await persistence.loadSystemMonitorLayout(macID)
                await send(.systemMonitorLayoutLoaded(generation, macID, .success(layout)))
            } catch {
                await send(.systemMonitorLayoutLoaded(generation, macID, .failure))
            }
        }
    }

    func selectedMac(from macs: [PairedMac], persistedID: UUID?) -> PairedMac? {
        persistedID.flatMap { id in macs.first { $0.id == id } } ?? macs.first
    }
}

private extension RemoteConnectionEvent {
    /// The Mac whose connection state this event reports, if any.
    var connectionMacID: UUID? {
        switch self {
        case let .connecting(id), let .sessionStarted(id, _), let .authenticated(id), let .offline(id, _), let .revoked(id):
            id
        case .persistenceRestored, .catalog, .catalogInvalidated, .statusSnapshot, .status, .action, .soundMixer,
             .systemMonitor, .brightness, .menuBarSpacing, .homeAssistant, .homeAssistantResult, .screenshots,
             .aphroditeLibraryChanged, .trackpad, .skywalkVoice:
            nil
        }
    }
}
