import RemoteCore

extension RemoteClientSession {
    /// Throws `upgradeRequired` below protocol 1.16 and sends nothing: an unknown message would end the session.
    func setHomeAssistantSubscription(_ subscription: RemoteHomeAssistantSubscription) async throws {
        guard protocolVersion.supportsHomeAssistantRemote else { throw Self.homeAssistantUpgradeRequired }
        try await sendMessage(.homeAssistantSubscriptionUpdate(subscription))
    }

    func sendHomeAssistant(_ command: RemoteHomeAssistantCommand) async throws {
        guard protocolVersion.supportsHomeAssistantRemote else { throw Self.homeAssistantUpgradeRequired }
        try await sendMessage(.homeAssistantCommand(command))
    }

    private static let homeAssistantUpgradeRequired = RemoteProtocolError(
        code: .upgradeRequired,
        message: "Home Assistant requires a newer OnlySwitch"
    )
}
