import OnlyControl
import RemoteCore
import Switches

/// Maps OnlyControl's now-playing model to the remote contract. Back Noises is a media module too; its symbol artwork maps to no thumbnail.
enum RemoteMediaStatusMapper {
    static func source(for type: SwitchType) -> OnlyControlMediaSource? {
        switch type {
        case .radioStation: .radio
        case .applemusic: .appleMusic
        case .spotify: .spotify
        case .backNoises: .backgroundNoise
        default: nil
        }
    }

    static func status(from snapshot: NowPlayingSnapshot, artwork: RemoteMediaArtwork?) -> RemoteMediaStatus {
        RemoteMediaStatus(
            title: snapshot.title, subtitle: snapshot.subtitle, isPlaying: snapshot.isPlaying,
            commands: Set(snapshot.commands.map(remoteCommand)), access: remoteAccess(snapshot.access), artwork: artwork
        )
    }

    static func remoteCommand(_ command: NowPlayingCommand) -> RemoteMediaCommand {
        switch command {
        case .playPause: .playPause
        case .next: .next
        case .previous: .previous
        }
    }

    static func nowPlayingCommand(_ command: RemoteMediaCommand) -> NowPlayingCommand {
        switch command {
        case .playPause: .playPause
        case .next: .next
        case .previous: .previous
        }
    }

    static func remoteAccess(_ access: NowPlayingAccess) -> RemoteMediaAccess {
        switch access {
        case .notRequired: .notRequired
        case .granted: .granted
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .appNotRunning: .appNotRunning
        case .unavailable: .unavailable
        }
    }
}
