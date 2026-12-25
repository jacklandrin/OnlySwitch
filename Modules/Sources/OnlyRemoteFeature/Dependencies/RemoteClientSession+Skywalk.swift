import RemoteCore

extension RemoteClientSession {
    /// An unknown message closes the session on an older Mac, so nothing is sent to one below 1.14.
    func sendSkywalkVoice(_ message: RemoteSkywalkVoiceMessage) async throws {
        guard protocolVersion.supportsSkywalkVoiceRemote else {
            throw RemoteProtocolError(code: .upgradeRequired, message: "Skywalk microphone requires a newer OnlySwitch")
        }
        try await sendMessage(.skywalkVoice(message))
    }
}
