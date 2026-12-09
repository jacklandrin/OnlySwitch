import Extensions
import Foundation
import OnlyControl
import OnlySwitchPersistence

/// Radio and background noise, which are played by OnlySwitch itself.
@MainActor
enum NowPlayingLocalLive {
    private static var faviconCache: (id: UUID, url: URL?)?

    static func snapshot(_ source: OnlyControlMediaSource) -> NowPlayingSnapshot {
        guard Preferences.shared.radioEnable else { return .idle(source, access: .unavailable) }
        switch source {
        case .radio: return radio()
        case .backgroundNoise: return noise()
        case .appleMusic, .spotify: return .idle(source, access: .unavailable)
        }
    }

    static func perform(_ command: NowPlayingCommand, source: OnlyControlMediaSource) {
        guard Preferences.shared.radioEnable else { return }
        switch (source, command) {
        case (.radio, .playPause), (.backgroundNoise, .playPause):
            // The same path as the tile, so notifications, downloads and auto-stop stay in sync.
            source.switchType.doSwitch()
        case (.radio, .next): RadioStationSwitch.shared.playerItem.nextStation()
        case (.radio, .previous): RadioStationSwitch.shared.playerItem.previousStation()
        case (.backgroundNoise, .next): BackNoisesTrackManager.shared.changeTrack(action: .next)
        case (.backgroundNoise, .previous): BackNoisesTrackManager.shared.changeTrack(action: .previous)
        default: break
        }
    }

    private static func radio() -> NowPlayingSnapshot {
        let item = RadioStationSwitch.shared.playerItem
        let artwork = favicon(for: item.id).map(NowPlayingArtwork.remote) ?? .symbol("radio")
        return NowPlayingSnapshot(
            source: .radio, title: nonEmpty(item.title), subtitle: nonEmpty(item.streamInfo), artwork: artwork,
            isPlaying: item.isPlaying, progress: nil, commands: [.playPause, .next, .previous], access: .notRequired
        )
    }

    private static func noise() -> NowPlayingSnapshot {
        let manager = BackNoisesTrackManager.shared
        let track = manager.currentTrack.rawValue
        return NowPlayingSnapshot(
            source: .backgroundNoise, title: track.localized(), subtitle: "Back Noises".localized(),
            artwork: .symbol(NowPlayingAutomation.noiseSymbol(for: track)),
            isPlaying: manager.currentBackNoisesItem.isPlaying, progress: nil,
            commands: [.playPause, .next, .previous], access: .notRequired
        )
    }

    /// Cached per station so the 2 s poll does not fetch from Core Data every time.
    private static func favicon(for id: UUID) -> URL? {
        if let faviconCache, faviconCache.id == id { return faviconCache.url }
        let url = RadioStations.fetchResult.first { $0.id == id }?.favicon
            .flatMap(URL.init(string:))
            .flatMap { ["https", "http"].contains($0.scheme?.lowercased()) ? $0 : nil }
        faviconCache = (id, url)
        return url
    }

    private static func nonEmpty(_ value: String) -> String? { value.isEmpty ? nil : value }
}
