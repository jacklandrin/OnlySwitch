import ComposableArchitecture
import Foundation
import RemoteCore

extension RemoteAppFeature {
    /// What the visible page needs. The tab and the open gallery show everything ticked and also the placed
    /// modules, whose entity may no longer be ticked; the Customize page only the placed modules.
    /// Never more than `RemoteHomeAssistantLimits.scopeIDs` ids, the first ones in display order.
    func homeAssistantScope(_ state: State) -> RemoteHomeAssistantScope {
        guard state.isForegrounded else { return .none }
        // After a change of the Mac, Customize still holds the modules of the one before for a moment.
        let placed = state.customize.macID == state.selectedMacID ? state.customize.placedHomeAssistantIDs : []
        return switch state.selectedPage {
        case .homeAssistant: .all(and: placed)
        case .customize: state.customize.isGalleryPresented ? .all(and: placed) : .entities(placed)
        default: .none
        }
    }

    /// Tells the feature when that changed, or when a Mac is connected that was not asked yet.
    func homeAssistantDemand(state: State) -> Effect<Action> {
        let scope = homeAssistantScope(state)
        guard scope != state.homeAssistant.scope || state.homeAssistant.needsSubscription else { return .none }
        return .send(.homeAssistant(.scopeChanged(scope)))
    }

    /// The part of `syncSettingsState` for Home Assistant. Another Mac starts with nothing of the one before.
    func syncHomeAssistantState(_ state: inout State) {
        let selectedID = state.selectedMacID
        if state.homeAssistant.selectedMacID != selectedID {
            state.homeAssistant.selectedMacID = selectedID
            state.homeAssistant.clearLiveData()
        }
        guard let selectedID else {
            state.homeAssistant.connectionState = .idle
            return
        }
        if state.pairedMacs[id: selectedID]?.requiresPairing == true {
            state.homeAssistant.connectionState = .revoked
        } else if state.connectedMacIDs.contains(selectedID) {
            state.homeAssistant.connectionState = .authenticated
        } else if state.homeAssistant.connectionState != .connecting {
            state.homeAssistant.connectionState = .offline(nil)
        }
        // While nothing is forwarded, the feature does not learn of the lost connection by itself.
        if state.homeAssistant.connectionState != .authenticated, state.homeAssistant.needsConnectionEvents == false {
            state.homeAssistant.forgetConnection()
        }
    }

    /// The counterpart of `cancelStaleMenuBarSpacing`: commands carry no Mac.
    func cancelStaleHomeAssistant(from before: ScreenshotsContext, state: State) -> Effect<Action> {
        guard state.selectedMacID != before.macID else { return .none }
        return RemoteHomeAssistantFeature.cancelPendingCommands.map(Action.homeAssistant)
    }
}
