import ComposableArchitecture
import Foundation

extension RemoteAppFeature {
    func reduceCustomize(_ state: inout State, action: RemoteCustomizeFeature.Action) -> Effect<Action> {
        switch action {
        case .longPressRecognized, .editTapped:
            if state.customize.canEdit && state.customize.isEditing {
                state.$didDismissCustomizeEditingHint.withLock { $0 = true }
            }
            return syncCustomizeDemand(state)
        case .task:
            // Control tiles come from the Controls tab, so its catalog and statuses must load too.
            return .merge(.send(.dashboard(.task)), syncCustomizeDemand(state))
        case let .delegate(.plusRequired(macID)):
            guard canPresentCustomizeQuota(macID: macID, state: state) else { return .none }
            // Repeated denied taps can arrive while dismissal is in progress. Never open a sibling sheet early.
            guard state.pendingCustomizePaywallMacID == nil else { return .none }
            if state.customize.isGalleryPresented {
                state.pendingCustomizePaywallMacID = macID
                state.customize.isGalleryPresented = false
                state.customize.searchQuery = ""
                return syncCustomizeDemand(state)
            }
            return presentPaywall(.customizeControls, state: &state)
        case let .delegate(.operate(operation)):
            return .send(operation.ownerAction)
        default:
            return syncCustomizeDemand(state)
        }
    }

    func reduceCustomizeGalleryDidDismiss(_ state: inout State) -> Effect<Action> {
        let sourceMacID = state.pendingCustomizePaywallMacID
        state.pendingCustomizePaywallMacID = nil
        guard let sourceMacID,
              state.customize.isGalleryPresented == false,
              canPresentCustomizeQuota(macID: sourceMacID, state: state) else { return .none }
        return presentPaywall(.customizeControls, state: &state)
    }

    private func canPresentCustomizeQuota(macID: UUID, state: State) -> Bool {
        state.selectedMacID == macID && state.customize.macID == macID
            && state.selectedPage == .customize && state.plusAccess.canAccess == false
            && state.customize.modules.count >= RemoteCustomizeFeature.freeControlLimit
    }

    /// Streams Sound Mixer, Brightness and Menu Bar Spacing while Customize shows their sliders or the gallery offers them,
    /// subscribes Home Assistant for placed modules and the gallery,
    /// streams System Monitor and fetches agent usage while matching modules are placed (System Monitor also
    /// for the open gallery until a first snapshot),
    /// and keeps the statuses of placed controls subscribed.
    func syncCustomizeDemand(_ state: State) -> Effect<Action> {
        var effects = [
            soundMixerVisibility(state: state), brightnessVisibility(state: state),
            menuBarSpacingVisibility(state: state), homeAssistantDemand(state: state),
            systemMonitorVisibility(state: state), codexUsageVisibility(state: state),
            claudeUsageVisibility(state: state),
        ]
        let controlIDs = state.customize.placedControlIDs
        if state.dashboard.extraSubscriptionControlIDs != controlIDs {
            effects.append(.send(.dashboard(.extraSubscriptionsChanged(controlIDs))))
        }
        return .merge(effects)
    }

    /// One rule for every selection path (launch, select, pair, forget): an active page follows the root.
    func syncCustomizeSelection(_ state: State) -> Effect<Action> {
        guard state.customize.isActive, state.customize.macID != state.selectedMacID else { return .none }
        return .send(.customize(.selectedMacChanged(state.selectedMacID)))
    }

    /// Keeps the open gallery in step with the live tabs.
    func refreshCustomizeCatalog(_ state: inout State) {
        guard state.customize.isGalleryPresented else { return }
        let catalog = RemoteCustomizeCatalog(
            descriptors: Array(state.dashboard.descriptors),
            soundMixer: state.soundMixer.snapshot,
            brightness: state.brightness.snapshot,
            offersBattery: state.systemMonitor.offersBattery,
            homeAssistant: state.homeAssistant.offeredEntities,
            homeAssistantNoticeKey: state.homeAssistant.galleryNoticeKey
        )
        if state.customize.catalog != catalog { state.customize.catalog = catalog }
    }
}

extension RemoteCustomizeOperation {
    /// The owning tab's own action, so its send path, confirmation and Plus gate apply unchanged.
    var ownerAction: RemoteAppFeature.Action {
        switch self {
        case .agentUsageRefreshTapped(.codex): .codexUsage(.refreshTapped)
        case .agentUsageRefreshTapped(.claude): .claudeUsage(.refreshTapped)
        case let .controlTapped(id): .dashboard(.tileTapped(id))
        case let .mediaCommand(id, command): .dashboard(.mediaCommandTapped(id, command))
        case let .volumeChanged(target, value): .soundMixer(.volumeChanged(target: target, value: value))
        case let .volumeCommitted(target): .soundMixer(.volumeCommitted(target: target))
        case let .muteToggled(appID): .soundMixer(.muteToggled(appID: appID))
        case let .brightnessChanged(displayID, level): .brightness(.levelChanged(displayID: displayID, level: level))
        case let .brightnessCommitted(displayID): .brightness(.levelCommitted(displayID: displayID))
        case let .menuBarSpacingChanged(spacing): .menuBarSpacing(.spacingChanged(spacing))
        case .menuBarSpacingCommitted: .menuBarSpacing(.spacingCommitted)
        case let .homeAssistantAction(entityID, action): .homeAssistant(.actionTapped(entityID: entityID, action))
        case let .homeAssistantBrightnessChanged(entityID, percent):
            .homeAssistant(.brightnessChanged(entityID: entityID, percent: percent))
        case let .homeAssistantBrightnessCommitted(entityID): .homeAssistant(.brightnessCommitted(entityID: entityID))
        }
    }
}
