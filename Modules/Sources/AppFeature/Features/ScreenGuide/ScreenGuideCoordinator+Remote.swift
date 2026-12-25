import AppKit
import ScreenGuide

extension ScreenGuideCoordinator {
    func makeRemoteVoice() -> RemoteSkywalkVoiceController {
        RemoteSkywalkVoiceController(
            skywalk: .init(
                isLocked: { Self.isLocked },
                isRefusing: { [weak self] in self?.store.refusesRemote ?? true },
                press: { [weak self] in self?.talk(from: .remote) },
                release: { [weak self] in self?.store.send(.voice(.remoteReleased)) },
                cancel: { [weak self] in self?.store.send(.voice(.remoteCancelled)) },
                progress: { [weak self] in self?.store.remoteVoice }
            ),
            audio: .shared
        )
    }

    /// The coordinator lives as long as the app, so nothing ends this.
    func receiveRemoteVoice() {
        Task { [weak self] in
            for await item in RemoteSkywalkInbox.shared.items { self?.remoteVoice?.receive(item) }
        }
    }

    /// Nobody can see the panel, or somebody else is at the Mac.
    static var isLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
        return session["CGSSessionScreenIsLocked"] as? Bool == true
            || session[kCGSessionOnConsoleKey as String] as? Bool != true
            || CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }
}
