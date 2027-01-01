import ComposableArchitecture
import SwiftUI

extension RemoteAppFeature {
    func reduceRetryTapped(_ state: inout State) -> Effect<Action> {
        if let intent = state.pendingPersistenceIntent, state.isPersisting == false {
            state.isPersisting = true
            return persist(intent)
        }
        if state.rootIssue == .loadFailed {
            return .send(.task)
        }
        return .none
    }

    func reduceGlobalSettingsButtonTapped(_ state: inout State) -> Effect<Action> {
        guard state.requiredGlobalSettings == nil else { return .none }
        state.path.append(.globalSettings(.init(
            tabConfiguration: state.tabConfiguration,
            isKeepingScreenAwake: state.isKeepingScreenAwake,
            pairedMacs: state.pairedMacs,
            selectedMacID: state.selectedMacID,
            connectionStatuses: connectionStatuses(state),
            showsSkywalkSection: state.skywalk.isAvailable
        )))
        return .none
    }

    func reduceControlsConfigurationButtonTapped(_ state: inout State) -> Effect<Action> {
        guard state.requiredGlobalSettings == nil,
              state.selectedMacID != nil else { return .none }
        state.controlsConfiguration = .init(
            pairedMacs: state.pairedMacs,
            selectedMacID: state.selectedMacID,
            connectionStatuses: connectionStatuses(state)
        )
        return .none
    }

    func reduceScenePhaseChanged(_ state: inout State, foregrounded: Bool) -> Effect<Action> {
        state.isForegrounded = foregrounded
        state.lifecycleGeneration &+= 1
        let generation = state.lifecycleGeneration
        let keepScreenAwake = foregrounded && state.isKeepingScreenAwake
        var effects: [Effect<Action>] = state.path.ids.compactMap { id in
            switch state.path[id: id] {
            case .globalSettings:
                return .send(.path(.element(
                    id: id,
                    action: .globalSettings(.foregroundChanged(foregrounded))
                )))
            case .controlsConfiguration:
                return .send(.path(.element(
                    id: id,
                    action: .controlsConfiguration(.foregroundChanged(foregrounded))
                )))
            case .monitorConfiguration, nil:
                return nil
            }
        }
        if state.requiredGlobalSettings != nil {
            effects.append(.send(.requiredGlobalSettings(.foregroundChanged(foregrounded))))
        }
        if state.controlsConfiguration != nil {
            effects.append(.send(.controlsConfiguration(.presented(.foregroundChanged(foregrounded)))))
        }
        if foregrounded == false, state.systemMonitor.isVisible {
            effects.append(.send(.systemMonitor(.visibilityChanged(false))))
        } else if systemMonitorShouldBeVisible(state) {
            effects.append(.send(.systemMonitor(.visibilityChanged(true))))
        }
        effects.append(trackpadVisibility(state: state))
        effects.append(soundMixerVisibility(state: state))
        effects.append(brightnessVisibility(state: state))
        effects.append(menuBarSpacingVisibility(state: state))
        effects.append(homeAssistantDemand(state: state))
        effects.append(screenshotsVisibility(state: state))
        effects.append(.send(.codexUsage(.visibilityChanged(codexUsageShouldBeVisible(state)))))
        effects.append(.send(.claudeUsage(.visibilityChanged(claudeUsageShouldBeVisible(state)))))
        effects.append(
            .run { [connection] send in
                await connection.setForegrounded(foregrounded)
                await send(.lifecycleResponse(generation))
            }
            .cancellable(id: CancelID.lifecycle, cancelInFlight: true)
        )
        effects.append(.run { [idleTimer] _ in
            await idleTimer.setIdleTimerDisabled(keepScreenAwake)
        })
        return .merge(effects)
    }

    func reducePageSelected(_ state: inout State, page: RemoteAppPage) -> Effect<Action> {
        guard state.tabConfiguration.isVisible(page), state.selectedPage != page else { return .none }
        state.pageTransitionDirection = .between(state.selectedPage, page, in: state.tabConfiguration.visiblePages)
        state.selectedPage = page
        return .merge(
            state.customize.isEditing && page != .customize ? .send(.customize(.doneTapped)) : .none,
            pageVisibility(state.systemMonitor.isVisible, systemMonitorShouldBeVisible(state)) { .systemMonitor(.visibilityChanged($0)) },
            trackpadVisibility(state: state),
            soundMixerVisibility(state: state),
            brightnessVisibility(state: state),
            menuBarSpacingVisibility(state: state),
            homeAssistantDemand(state: state),
            screenshotsVisibility(state: state),
            pageVisibility(state.codexUsage.isVisible, codexUsageShouldBeVisible(state)) { .codexUsage(.visibilityChanged($0)) },
            pageVisibility(state.claudeUsage.isVisible, claudeUsageShouldBeVisible(state)) { .claudeUsage(.visibilityChanged($0)) },
            page.requiresPlus || (page == .customize && state.customize.containsPlusModules)
                ? .send(.plusAccess(.refresh)) : .none
        )
    }

    /// Page changes resend a child's visibility, so its tab re-fetches or re-streams on every show, except
    /// when the child stays visible across the change (Customize with its modules and the owning tab):
    /// it is already streaming or has just fetched, so resending would only repeat the Mac request.
    private func pageVisibility(_ wasVisible: Bool, _ isVisible: Bool, _ action: (Bool) -> Action) -> Effect<Action> {
        wasVisible && isVisible ? .none : .send(action(isVisible))
    }

    func reducePageTabBarRevealChanged(_ state: inout State, isRevealed: Bool) {
        state.isPageTabBarRevealed = isRevealed
        if isRevealed {
            state.$didShowRightTabBarHint.withLock { $0 = true }
        } else {
            state.isPointerOverPageTabBar = false
        }
    }

    /// iPad pointer reached the right edge: reveal the bar. The pointer may rest beside or away from the
    /// bar, where no hover exit would ever arrive, so the auto-hide delay starts now; hovering the bar cancels it.
    func reducePageTabBarEdgeHovered(_ state: inout State) -> Effect<Action> {
        guard state.isPageTabBarRevealed == false else { return .none }
        reducePageTabBarRevealChanged(&state, isRevealed: true)
        return schedulePageTabBarAutoHide(state)
    }

    /// iPad pointer over the revealed bar keeps it open; leaving it hides the bar after the auto-hide delay.
    func reducePageTabBarPointerHoverChanged(_ state: inout State, isHovering: Bool) -> Effect<Action> {
        guard state.isPageTabBarRevealed else {
            state.isPointerOverPageTabBar = false
            return .none
        }
        state.isPointerOverPageTabBar = isHovering
        return isHovering ? .cancel(id: CancelID.pageTabBarAutoHide) : schedulePageTabBarAutoHide(state)
    }

    /// After a vertical scrub the bar slides back into the edge once the user has left it alone for a moment.
    /// A pointer still resting on the bar keeps it open; leaving starts the delay instead.
    func reducePageTabBarScrubEnded(_ state: inout State) -> Effect<Action> {
        guard state.isPointerOverPageTabBar == false else { return .none }
        return schedulePageTabBarAutoHide(state)
    }

    func schedulePageTabBarAutoHide(_ state: State) -> Effect<Action> {
        guard state.isPageTabBarRevealed else { return .none }
        return .run { [clock] send in
            try await clock.sleep(for: Self.pageTabBarAutoHideDelay)
            await send(.pageTabBarRevealChanged(false), animation: .snappy)
        }
        .cancellable(id: CancelID.pageTabBarAutoHide, cancelInFlight: true)
    }

    static let pageTabBarAutoHideDelay: Duration = .seconds(3)

    /// Opens the OnlyRemote Plus sheet, unless one is already up (slider drags ask on every step).
    func presentPaywall(_ feature: RemotePlusFeature, state: inout State) -> Effect<Action> {
        guard state.paywall == nil else { return .none }
        state.paywallFeature = feature
        state.paywall = .init()
        return .none
    }

    func reducePlusAccessEntitlementChanged(_ state: inout State) -> Effect<Action> {
        let entitlement = state.plusAccess.entitlement
        state.paywall?.entitlement = entitlement
        if case .active = entitlement { state.paywall?.purchasePending = false }
        let canAccess = state.plusAccess.canAccess
        state.trackpad.isEntitled = canAccess
        if canAccess { state.trackpad.isPaywallPresented = false }
        state.aphrodite.isEntitled = canAccess
        let soundMixerEntitlement: Effect<Action> = state.soundMixer.isEntitled == canAccess
            ? .none
            : .send(.soundMixer(.entitlementChanged(canAccess)))
        let brightnessEntitlement: Effect<Action> = state.brightness.isEntitled == canAccess
            ? .none
            : .send(.brightness(.entitlementChanged(canAccess)))
        let menuBarSpacingEntitlement: Effect<Action> = state.menuBarSpacing.isEntitled == canAccess
            ? .none
            : .send(.menuBarSpacing(.entitlementChanged(canAccess)))
        let homeAssistantEntitlement: Effect<Action> = state.homeAssistant.isEntitled == canAccess
            ? .none
            : .send(.homeAssistant(.entitlementChanged(canAccess)))
        let screenshotsEntitlement: Effect<Action> = state.screenshots.isEntitled == canAccess
            ? .none
            : .send(.screenshots(.entitlementChanged(canAccess)))
        let skywalkAccess: Effect<Action> = state.skywalk.access == state.skywalkAccess
            ? .none
            : .send(.skywalk(.accessChanged(state.skywalkAccess)))
        guard state.paywall != nil else {
            return .merge(
                soundMixerEntitlement, brightnessEntitlement, menuBarSpacingEntitlement, homeAssistantEntitlement,
                screenshotsEntitlement, skywalkAccess
            )
        }
        return .merge(
            soundMixerEntitlement,
            brightnessEntitlement,
            menuBarSpacingEntitlement,
            homeAssistantEntitlement,
            screenshotsEntitlement,
            skywalkAccess,
            .send(.paywall(.presented(.authoritativeEntitlementUpdated(entitlement))))
        )
    }

    func reduceDashboardTask(_ state: inout State) -> Effect<Action> {
        let needsSynchronization = state.dashboard.pairedMacs != state.pairedMacs
            || state.dashboard.selectedMacID != state.selectedMacID
        state.dashboard.isActive = true
        guard needsSynchronization else { return .none }
        syncDashboardState(&state)
        return .send(.dashboard(.task))
    }

    func reduceTabConfigurationChanged(_ state: inout State, configuration: RemoteTabConfiguration) -> Effect<Action> {
        state.tabConfiguration = configuration
        state.requiredGlobalSettings?.tabConfiguration = configuration
        for id in state.path.ids {
            if case var .globalSettings(settings) = state.path[id: id] {
                settings.tabConfiguration = configuration
                state.path[id: id] = .globalSettings(settings)
            }
        }
        guard configuration.isVisible(state.selectedPage) == false else { return .none }
        return .send(.pageSelected(.controls))
    }

    func reduceGlobalSettingsAllMacsRemoved(_ state: inout State) -> Effect<Action> {
        state.pairedMacs.removeAll()
        state.connectedMacIDs.removeAll()
        state.selectedMacID = nil
        state.path.removeAll()
        state.requiredGlobalSettings = .init(isSetupRequired: true, tabConfiguration: state.tabConfiguration)
        state.hasCompletedInitialSetup = false
        invalidateMetadataRefresh(state: &state)
        return .merge(
            .cancel(id: CancelID.metadataRefresh),
            clearedSelection(state: &state)
        )
    }

    func reduceControlsConfigurationAllMacsRemoved(_ state: inout State) -> Effect<Action> {
        state.pairedMacs.removeAll()
        state.connectedMacIDs.removeAll()
        state.selectedMacID = nil
        state.path.removeAll()
        state.requiredGlobalSettings = .init(isSetupRequired: true, tabConfiguration: state.tabConfiguration)
        state.hasCompletedInitialSetup = false
        invalidateMetadataRefresh(state: &state)
        return .merge(
            .cancel(id: CancelID.metadataRefresh),
            clearedSelection(state: &state)
        )
    }
}
