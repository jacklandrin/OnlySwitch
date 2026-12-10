import AppKit
import Extensions
import MediaPlayer

/// Media keys and Control Center commands that target the current playback owner.
enum OwnPlaybackRemoteCommand: Equatable, Sendable {
    case play, pause, toggle, next, previous
}

/// `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` wiring for `OwnPlaybackController`.
/// MediaPlayer may invoke handlers off the main thread, so only the user's intent crosses that boundary.
@MainActor
final class OwnPlaybackNowPlaying {
    private static let artworkSize = CGSize(width: 100, height: 100)
    private var artwork: MPMediaItemArtwork?
    private var lastTitle: String?

    /// Mirrors the snapshot into the Now Playing widget.
    func apply(_ snapshot: OwnPlaybackSnapshot) {
        let center = MPNowPlayingInfoCenter.default()
        guard snapshot.isActive else {
            center.playbackState = .paused
            return
        }
        if lastTitle != snapshot.title || center.nowPlayingInfo == nil {
            publishInfo(title: snapshot.title)
        }
        center.nowPlayingInfo?[MPMediaItemPropertyAlbumTitle] = snapshot.trackInfo.isEmpty ? nil : snapshot.trackInfo
        center.playbackState = .playing
    }

    func setRemoteCommandsEnabled(_ enabled: Bool, handler: @escaping @MainActor (OwnPlaybackRemoteCommand) -> Void) {
        enabled ? configureRemoteCommands(handler) : clearCommandCenter()
    }

    private func publishInfo(title: String) {
        lastTitle = title
        var info: [String: Any] = [MPMediaItemPropertyTitle: title.isEmpty ? "OnlySwitch" : title]
        if let artwork = makeArtwork() { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func makeArtwork() -> MPMediaItemArtwork? {
        if let artwork { return artwork }
        guard let image = NSImage(named: "AppIcon")?.resize(withSize: NSSize(width: Self.artworkSize.width,
                                                                              height: Self.artworkSize.height))
        else { return nil }
        guard let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let made = MPMediaItemArtwork(boundsSize: Self.artworkSize,
                                      requestHandler: Self.artworkRequestHandler(image: bitmap, size: Self.artworkSize))
        artwork = made
        return made
    }

    private func configureRemoteCommands(_ handler: @escaping @MainActor (OwnPlaybackRemoteCommand) -> Void) {
        publishInfo(title: "")
        MPNowPlayingInfoCenter.default().playbackState = .paused
        let center = MPRemoteCommandCenter.shared()
        let bindings: [(MPRemoteCommand, OwnPlaybackRemoteCommand)] = [
            (center.playCommand, .play), (center.pauseCommand, .pause), (center.togglePlayPauseCommand, .toggle),
            (center.nextTrackCommand, .next), (center.previousTrackCommand, .previous)
        ]
        for (command, intent) in bindings {
            command.isEnabled = true
            command.removeTarget(nil)
            command.addTarget(handler: Self.remoteCommandHandler(for: intent, handler: handler))
        }
    }

    /// MediaPlayer's legacy block parameters do not declare sendability. Explicitly sendable
    /// callbacks prevent them from inheriting this class's main-actor isolation.
    nonisolated static func artworkRequestHandler(image: CGImage, size: CGSize) -> @Sendable (CGSize) -> NSImage {
        { @Sendable _ in
            // Share only the immutable bitmap; each request owns its AppKit image wrapper.
            NSImage(cgImage: image, size: size)
        }
    }

    nonisolated static func remoteCommandHandler(
        for intent: OwnPlaybackRemoteCommand,
        handler: @escaping @MainActor (OwnPlaybackRemoteCommand) -> Void
    ) -> @Sendable (MPRemoteCommandEvent?) -> MPRemoteCommandHandlerStatus {
        { @Sendable _ in
            Task { @MainActor in handler(intent) }
            return .success
        }
    }

    private func clearCommandCenter() {
        lastTitle = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .unknown
        let center = MPRemoteCommandCenter.shared()
        for command in [center.nextTrackCommand, center.previousTrackCommand, center.playCommand,
                        center.pauseCommand, center.togglePlayPauseCommand] {
            command.isEnabled = false
            command.removeTarget(nil)
        }
    }
}
