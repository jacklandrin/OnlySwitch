import ComposableArchitecture
import Foundation
import RemoteCore

@Reducer
struct GlobalSettingsFeature {
    @ObservableState
    struct State: Equatable {
        #if DEBUG
        var debugMenu = RemoteDebugMenuFeature.State()
        #endif
        let isSetupRequired: Bool
        var tabConfiguration: RemoteTabConfiguration
        var isKeepingScreenAwake: Bool
        var pairedMacs: IdentifiedArrayOf<PairedMac>
        var selectedMacID: UUID?
        var connectionStatuses: [UUID: MacConnectionStatus]
        /// Read only here; `RemoteSkywalkFeature` decides whether a wish to turn it on comes true.
        @SharedReader(.appStorage("onlyremoteShowsSkywalkButton")) var showsSkywalkButton = false
        let showsSkywalkSection: Bool
        @Presents var pairing: PairingFeature.State?
        @Presents var management: MacManagementFeature.State?

        init(
            isSetupRequired: Bool = false,
            tabConfiguration: RemoteTabConfiguration = RemoteTabPreferencesClient.preferenceSeed(),
            isKeepingScreenAwake: Bool = RemoteIdleTimerClient.preferenceSeed(),
            pairedMacs: IdentifiedArrayOf<PairedMac> = [],
            selectedMacID: UUID? = nil,
            connectionStatuses: [UUID: MacConnectionStatus] = [:],
            showsSkywalkSection: Bool = false
        ) {
            self.isSetupRequired = isSetupRequired
            self.tabConfiguration = tabConfiguration
            self.isKeepingScreenAwake = isKeepingScreenAwake
            self.pairedMacs = pairedMacs
            self.selectedMacID = selectedMacID
            self.connectionStatuses = connectionStatuses
            self.showsSkywalkSection = showsSkywalkSection
        }
    }

    enum Action: Equatable {
        #if DEBUG
        case debugMenu(RemoteDebugMenuFeature.Action)
        #endif
        case pairNewMacTapped
        case selectMac(UUID)
        case manageMac(UUID)
        case keepScreenAwakeToggled(Bool)
        case tabVisibilityChanged(RemoteAppPage, Bool)
        case membershipTapped
        case skywalkButtonToggled(Bool)
        case pairing(PresentationAction<PairingFeature.Action>)
        case management(PresentationAction<MacManagementFeature.Action>)
        case foregroundChanged(Bool)
        case delegate(Delegate)
    }

    @Dependency(\.remoteIdleTimer) var idleTimer
    @Dependency(\.remoteTabPreferences) var tabPreferences

    enum Delegate: Equatable {
        case paired(PairedMac)
        case selectedMacChanged(PairedMac)
        case endpointChanged(UUID, RemoteDirectEndpoint?)
        case macForgotten(UUID)
        case allMacsRemoved
        case openMembership
        case tabConfigurationChanged(RemoteTabConfiguration)
        case skywalkButtonToggled(Bool)
    }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            // `ifLet` clears the presented pairing on `.dismiss` after the reducers it wraps have run,
            // so a dismissal must be dropped here, before it reaches `ifLet`, to keep finalization alive.
            if case .pairing(.dismiss) = action, state.pairing?.isFinalizing == true { return .none }
            if case .management(.dismiss) = action, state.management?.isSavingEndpoint == true { return .none }
            return features.reduce(into: &state, action: action)
        }
    }

    @ReducerBuilder<State, Action>
    private var features: some ReducerOf<Self> {
        #if DEBUG
        Scope(state: \.debugMenu, action: \.debugMenu) { RemoteDebugMenuFeature() }
        #endif
        Reduce { state, action in
            switch action {
            #if DEBUG
            case .debugMenu:
                return .none
            #endif

            case .pairNewMacTapped:
                state.pairing = PairingFeature.State()
                return .none

            case let .selectMac(id):
                guard let mac = state.pairedMacs[id: id], id != state.selectedMacID else { return .none }
                state.selectedMacID = id
                return .send(.delegate(.selectedMacChanged(mac)))

            case let .manageMac(id):
                guard let mac = state.pairedMacs[id: id] else { return .none }
                let status = mac.requiresPairing ? .needsPairing : (state.connectionStatuses[id] ?? .unknown)
                state.management = .init(mac: mac, connectionStatus: status)
                return .none

            case let .keepScreenAwakeToggled(isEnabled):
                state.isKeepingScreenAwake = isEnabled
                return .run { _ in
                    await idleTimer.savePreference(isEnabled)
                }

            case let .tabVisibilityChanged(page, isVisible):
                guard page.isAlwaysVisible == false, state.tabConfiguration.isVisible(page) != isVisible else { return .none }
                state.tabConfiguration.setVisibility(isVisible, for: page)
                tabPreferences.save(state.tabConfiguration)
                return .send(.delegate(.tabConfigurationChanged(state.tabConfiguration)))

            case .membershipTapped:
                return .send(.delegate(.openMembership))

            case let .skywalkButtonToggled(isOn):
                return .send(.delegate(.skywalkButtonToggled(isOn)))

            case let .pairing(.presented(.delegate(.paired(mac)))):
                state.pairing = nil
                state.pairedMacs.updateOrAppend(mac)
                state.selectedMacID = mac.id
                return .send(.delegate(.paired(mac)))

            case .pairing(.presented(.delegate(.cancelled))):
                state.pairing = nil
                return .none

            case .pairing(.dismiss):
                state.pairing = nil
                return .none

            case let .foregroundChanged(isForegrounded):
                guard state.pairing != nil else { return .none }
                return .send(.pairing(.presented(.foregroundChanged(isForegrounded))))

            case let .management(.presented(.delegate(.endpointChanged(id, endpoint)))):
                guard state.pairedMacs[id: id] != nil else { return .none }
                state.pairedMacs[id: id]?.tailscaleEndpoint = endpoint
                return .send(.delegate(.endpointChanged(id, endpoint)))

            case let .management(.presented(.delegate(.rePair(id)))):
                guard state.pairedMacs[id: id] != nil else { return .none }
                state.management = nil
                state.pairing = PairingFeature.State()
                return .none

            case let .management(.presented(.delegate(.forgotten(id)))):
                state.management = nil
                let wasSelected = state.selectedMacID == id
                state.pairedMacs.remove(id: id)
                state.connectionStatuses[id] = nil
                if state.pairedMacs.isEmpty {
                    state.selectedMacID = nil
                    return .send(.delegate(.allMacsRemoved))
                }
                var effects: [Effect<Action>] = [.send(.delegate(.macForgotten(id)))]
                if wasSelected, let fallback = state.pairedMacs.first {
                    state.selectedMacID = fallback.id
                    effects.append(.send(.delegate(.selectedMacChanged(fallback))))
                }
                return .merge(effects)

            case .management(.dismiss):
                state.management = nil
                return .none

            case .pairing, .management, .delegate:
                return .none
            }
        }
        .ifLet(\.$pairing, action: \.pairing) { PairingFeature() }
        .ifLet(\.$management, action: \.management) { MacManagementFeature() }
    }
}
