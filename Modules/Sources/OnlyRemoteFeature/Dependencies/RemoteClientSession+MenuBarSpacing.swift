import RemoteCore

extension RemoteClientSession {
    func setMenuBarSpacingStreaming(_ enabled: Bool) async throws {
        guard protocolVersion.supportsMenuBarSpacingRemote else { throw Self.menuBarSpacingUpgradeRequired }
        try await sendMessage(.menuBarSpacingSubscriptionUpdate(enabled))
    }

    func sendMenuBarSpacing(_ command: RemoteMenuBarSpacingCommand) async throws {
        guard protocolVersion.supportsMenuBarSpacingRemote else { throw Self.menuBarSpacingUpgradeRequired }
        try await sendMessage(.menuBarSpacingCommand(command))
    }

    private static let menuBarSpacingUpgradeRequired = RemoteProtocolError(
        code: .upgradeRequired,
        message: "Menu Bar Spacing requires a newer OnlySwitch"
    )
}
