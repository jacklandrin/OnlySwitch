import Foundation
import RemoteCore

extension RemoteClientSession {
    static let trackpadUpgradeRequired = RemoteProtocolError(
        code: .upgradeRequired,
        message: "Trackpad requires a newer OnlySwitch"
    )

    func requestTrackpadStatus(prompt: Bool) async throws {
        guard protocolVersion.supportsTrackpadRemote else { throw Self.trackpadUpgradeRequired }
        try await sendMessage(.trackpadStatusRequest(prompt: prompt))
    }

    func sendTrackpad(_ events: [RemoteTrackpadEvent]) async throws {
        guard protocolVersion.supportsTrackpadRemote else { throw Self.trackpadUpgradeRequired }
        let batch = RemoteTrackpadLimits.sanitized(events)
        guard batch.isEmpty == false else { return }
        try await sendMessage(.trackpadEvents(batch))
    }
}
