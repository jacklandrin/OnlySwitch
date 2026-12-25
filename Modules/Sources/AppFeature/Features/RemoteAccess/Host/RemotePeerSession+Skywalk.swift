import Foundation
import RemoteCore

extension RemotePeerSession {
    func handleSkywalkVoice(_ message: RemoteSkywalkVoiceMessage) throws {
        guard negotiatedVersion?.supportsSkywalkVoiceRemote == true else {
            throw RemoteProtocolError(code: .actionNotSupported, message: "Skywalk microphone requires a newer OnlySwitch")
        }
        let statuses = skywalkStatuses ?? startSkywalkStatuses()
        skywalk.handle(id, message) { statuses.yield($0) }
    }

    /// One sender, so the statuses keep their order.
    private func startSkywalkStatuses() -> AsyncStream<RemoteSkywalkVoiceStatus>.Continuation {
        let (stream, continuation) = AsyncStream.makeStream(of: RemoteSkywalkVoiceStatus.self)
        skywalkStatuses = continuation
        skywalkStatusTask = Task { [weak self] in
            for await status in stream {
                guard let self, (try? await self.sendEncrypted(.skywalkVoiceStatus(status))) != nil else { return }
            }
        }
        return continuation
    }

    func endSkywalkVoice() {
        skywalkStatusTask?.cancel()
        skywalkStatusTask = nil
        skywalkStatuses?.finish()
        skywalkStatuses = nil
        skywalk.endSession(id)
    }
}
