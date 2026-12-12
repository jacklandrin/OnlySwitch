import OnlyControl
import RemoteCore
import Switches

/// Now-playing details for the three remote media controls. Never launches a player or prompts.
struct RemoteMediaStatusProvider: Sendable {
    var status: @MainActor @Sendable (SwitchType) async -> RemoteMediaStatus?

    static let unavailable = Self { _ in nil }

    static func make(nowPlaying: NowPlayingClient, artworkStore: RemoteMediaArtworkStore) -> Self {
        Self { type in
            guard let source = RemoteMediaStatusMapper.source(for: type) else { return nil }
            let snapshot = await nowPlaying.snapshot(source)
            let artwork = await artworkStore.artwork(for: snapshot.artwork)
            return RemoteMediaStatusMapper.status(from: snapshot, artwork: artwork)
        }
    }

    static let live = make(nowPlaying: .appLive, artworkStore: .shared)
}
