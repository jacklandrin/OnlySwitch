import Foundation
import RemoteCore

extension RemotePeerSession {
    func requireTrackpad() throws {
        guard negotiatedVersion?.supportsTrackpadRemote == true else {
            throw RemoteProtocolError(
                code: .actionNotSupported,
                message: "Trackpad remote control requires a newer OnlySwitch"
            )
        }
    }

    func handleTrackpadStatusRequest(prompt: Bool) async throws {
        try requireTrackpad()
        let status = await trackpad.status(prompt)
        trackpadReportedDenied = !status.accessibilityGranted
        try await sendEncrypted(.trackpadStatus(status))
    }

    func handleTrackpadEvents(_ events: [RemoteTrackpadEvent]) async throws {
        try requireTrackpad()
        let posted = await trackpad.perform(id, RemoteTrackpadLimits.sanitized(events))
        // The session may have closed while this batch was posting; release anything it just pressed.
        if case .closed = state {
            await trackpad.endSession(id)
            return
        }
        if posted {
            trackpadReportedDenied = false
            return
        }
        guard trackpadReportedDenied == false else { return }
        trackpadReportedDenied = true
        try await sendEncrypted(.trackpadStatus(.init(accessibilityGranted: false)))
    }
}
