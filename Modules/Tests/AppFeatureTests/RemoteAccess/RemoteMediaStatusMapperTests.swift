import Foundation
import OnlyControl
import RemoteCore
import Switches
import Testing
@testable import AppFeature

struct RemoteMediaStatusMapperTests {
    @Test func onlyRadioMusicSpotifyAndBackNoisesAreMediaSources() {
        #expect(RemoteMediaStatusMapper.source(for: .radioStation) == .radio)
        #expect(RemoteMediaStatusMapper.source(for: .applemusic) == .appleMusic)
        #expect(RemoteMediaStatusMapper.source(for: .spotify) == .spotify)
        #expect(RemoteMediaStatusMapper.source(for: .backNoises) == .backgroundNoise)
        #expect(RemoteMediaStatusMapper.source(for: .darkMode) == nil)
    }

    @Test func snapshotFieldsMapOneToOne() {
        let snapshot = NowPlayingSnapshot(
            source: .spotify, title: "Song", subtitle: "Artist", artwork: .remote(URL(string: "https://i.scdn.co/a")!),
            isPlaying: true, progress: nil, commands: [.playPause, .next], access: .denied
        )
        let artwork = RemoteMediaArtwork(digest: "d", data: Data([1]))
        #expect(RemoteMediaStatusMapper.status(from: snapshot, artwork: artwork) == RemoteMediaStatus(
            title: "Song", subtitle: "Artist", isPlaying: true, commands: [.playPause, .next], access: .denied, artwork: artwork
        ))
    }

    @Test func idleNotRunningSnapshotHasNoCommands() {
        let status = RemoteMediaStatusMapper.status(from: .idle(.appleMusic, access: .appNotRunning), artwork: nil)
        #expect(status.commands.isEmpty)
        #expect(status.access == .appNotRunning)
        #expect(status.title == nil)
    }

    @Test func enumsMapBothWays() {
        for command in RemoteMediaCommand.allCases {
            #expect(RemoteMediaStatusMapper.remoteCommand(RemoteMediaStatusMapper.nowPlayingCommand(command)) == command)
        }
        let pairs: [(NowPlayingAccess, RemoteMediaAccess)] = [
            (.notRequired, .notRequired), (.granted, .granted), (.notDetermined, .notDetermined),
            (.denied, .denied), (.appNotRunning, .appNotRunning), (.unavailable, .unavailable),
        ]
        for (local, remote) in pairs { #expect(RemoteMediaStatusMapper.remoteAccess(local) == remote) }
    }

    @MainActor
    @Test func providerCombinesSnapshotAndArtworkAndSkipsOtherSwitches() async {
        let store = RemoteMediaArtworkStore(fetch: { _ in throw URLError(.notConnectedToInternet) })
        let provider = RemoteMediaStatusProvider.make(
            nowPlaying: NowPlayingClient(snapshot: { source in
                NowPlayingSnapshot(source: source, title: "Jazz FM", subtitle: nil, artwork: .symbol("radio"),
                                   isPlaying: false, progress: nil, commands: [.playPause, .next, .previous],
                                   access: .notRequired)
            }),
            artworkStore: store
        )
        let radio = await provider.status(.radioStation)
        #expect(radio?.title == "Jazz FM")
        #expect(radio?.commands == [.playPause, .next, .previous])
        #expect(radio?.artwork == nil)
        #expect(await provider.status(.darkMode) == nil)
        #expect(await provider.status(.backNoises)?.title == "Jazz FM")
    }
}
