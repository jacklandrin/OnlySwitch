import ComposableArchitecture
import Foundation

extension RemoteAccessSettingsFeature {
    func loadPairingInvitation(_ window: PairingWindow, state: State) -> Effect<Action> {
        guard case .listening = state.hostStatus, window.expiresAt > now else { return .none }
        let generation = state.pairingGeneration
        return .run { send in
            let addresses = await pairingAddresses.addresses()
            guard !Task.isCancelled else { return }
            guard let invitation = try? await remoteHost.pairingInvitation(window, addresses.lan, addresses.tailscale),
                  !Task.isCancelled else { return }
            await send(.pairingInvitationResponse(generation: generation, window: window, invitation: invitation))
        }
        .cancellable(id: CancelID.pairingInvitation, cancelInFlight: true)
    }
}
