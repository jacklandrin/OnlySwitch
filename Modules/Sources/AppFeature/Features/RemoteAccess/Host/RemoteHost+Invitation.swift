import Foundation
import RemoteCore

extension RemoteHost {
    /// Captures the identity already advertised by this listener, never a new installation read.
    func pairingInvitation(window: PairingWindow, lan: String?, tailscale: String?) throws -> RemotePairingInvitation? {
        guard let identity = pairingHostIdentity,
              lifecycle.isListening(generation: identity.generation),
              activePairingWindow() == window else { return nil }
        let local = lan.flatMap { try? RemoteDirectEndpoint(host: $0, port: identity.port) }
        let vpn = tailscale.flatMap { try? RemoteDirectEndpoint(host: $0, port: identity.port) }
        let invitation = RemotePairingInvitation(
            macID: identity.id, displayName: identity.name, protocolVersion: .current,
            code: window.code, expiresAt: window.expiresAt,
            lan: local?.isLAN == true ? local : nil,
            tailscale: vpn?.isTailscale == true ? vpn : nil
        )
        // Invalid names or code data must not replace the accessible text pairing path.
        _ = try invitation.encoded()
        return invitation
    }
}
