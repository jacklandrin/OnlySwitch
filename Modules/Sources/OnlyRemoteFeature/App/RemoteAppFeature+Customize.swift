import ComposableArchitecture
import Foundation

extension RemoteAppFeature {
    func reduceCustomize(_ state: inout State, action: RemoteCustomizeFeature.Action) -> Effect<Action> {
        switch action {
        case .task:
            // Control tiles come from the Controls tab, so its catalog and statuses must load too.
            return .merge(.send(.dashboard(.task)), syncCustomizeDemand(state))
        case let .delegate(.operate(operation)):
            return .send(operation.ownerAction)
        default:
            return syncCustomizeDemand(state)
        }
    }

    /// Streams Sound Mixer and Brightness while Customize shows their sliders or the gallery offers them,
    /// streams System Monitor and fetches agent usage while matching modules are placed,
    /// and keeps the statuses of placed controls subscribed.
    func syncCustomizeDemand(_ state: State) -> Effect<Action> {
        var effects = [
            soundMixerVisibility(state: state), brightnessVisibility(state: state),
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
            brightness: state.brightness.snapshot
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
        case let .volumeChanged(target, value): .soundMixer(.volumeChanged(target: target, value: value))
        case let .volumeCommitted(target): .soundMixer(.volumeCommitted(target: target))
        case let .muteToggled(appID): .soundMixer(.muteToggled(appID: appID))
        case let .brightnessChanged(displayID, level): .brightness(.levelChanged(displayID: displayID, level: level))
        case let .brightnessCommitted(displayID): .brightness(.levelCommitted(displayID: displayID))
        }
    }
}
