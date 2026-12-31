import Foundation
import RemoteCore

extension RemotePeerSession {
    func requireMenuBarSpacing() throws {
        guard negotiatedVersion?.supportsMenuBarSpacingRemote == true else {
            throw RemoteProtocolError(code: .actionNotSupported, message: "Menu Bar Spacing remote control requires a newer OnlySwitch")
        }
    }

    func startMenuBarSpacingStreaming() {
        stopMenuBarSpacingStreaming()
        let snapshots = menuBarSpacing.snapshots
        let hostID = id
        menuBarSpacingTask = Task { [weak self] in
            do {
                for await snapshot in snapshots(hostID) {
                    try Task.checkCancellation()
                    guard let self else { return }
                    try await self.sendEncrypted(.menuBarSpacingSnapshot(snapshot))
                }
            } catch {
                // Send failures end only the spacing stream; the session loop handles disconnects.
            }
        }
    }

    func stopMenuBarSpacingStreaming() {
        menuBarSpacingTask?.cancel()
        menuBarSpacingTask = nil
    }
}
