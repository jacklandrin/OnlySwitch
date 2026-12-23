import Foundation
import RemoteCore

extension PairingFeature.State {
    var pairingTarget: DiscoveredMac? {
        guard let selectedMacID else { return nil }
        let discovered = discoveredMacs[id: selectedMacID]
        guard let invitation, invitation.macID == selectedMacID else { return discovered }
        guard let endpoint = discovered?.endpoint ?? invitation.lan?.networkEndpoint
                ?? invitation.tailscale?.networkEndpoint else { return nil }
        return DiscoveredMac(
            id: invitation.macID, displayName: invitation.displayName,
            endpoint: endpoint, protocolVersion: invitation.protocolVersion,
            lanEndpoint: invitation.lan, tailscaleEndpoint: invitation.tailscale
        )
    }

    mutating func scan(_ text: String, now: Date) {
        clearInvitation()
        do {
            let scanned = try RemotePairingInvitation.decode(text, now: now)
            invitation = scanned
            selectedMacID = scanned.macID
            code = scanned.code
            issue = nil
        } catch RemotePairingInvitation.Failure.expired {
            issue = .expired
        } catch {
            issue = .invalidInvitation
        }
    }

    mutating func clearInvitation() {
        guard invitation != nil else { return }
        invitation = nil
        code = ""
        if let selectedMacID, discoveredMacs[id: selectedMacID] == nil {
            self.selectedMacID = nil
        }
    }
}
