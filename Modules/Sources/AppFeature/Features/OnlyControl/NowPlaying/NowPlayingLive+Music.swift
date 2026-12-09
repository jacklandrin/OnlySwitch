import AppKit
import Extensions
import OnlyControl

/// Apple Music and Spotify. Polling never launches a player and never shows the Automation prompt;
/// only `requestAccess` (a "Grant Access" tap) may ask.
@MainActor
enum NowPlayingMusicLive {
    static let appleMusicBundleID = "com.apple.Music"
    static let spotifyBundleID = "com.spotify.client"

    private struct CachedArtwork {
        let key: String
        let artwork: NowPlayingArtwork?
    }

    private static var appleMusicArtwork: CachedArtwork?

    static func bundleID(for source: OnlyControlMediaSource) -> String? {
        switch source {
        case .appleMusic: appleMusicBundleID
        case .spotify: spotifyBundleID
        case .radio, .backgroundNoise: nil
        }
    }

    static func runningProcessIdentifier(bundleID: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }

    /// Never prompts: `askUserIfNeeded` is false.
    static func permission(bundleID: String) -> NowPlayingAccess {
        guard let pid = runningProcessIdentifier(bundleID: bundleID) else { return .appNotRunning }
        return NowPlayingAutomation.access(
            for: NowPlayingAutomation.automationStatus(processIdentifier: pid, askUserIfNeeded: false)
        )
    }

    /// Runs the blocking system prompt off the main actor.
    nonisolated static func requestAccess(_ source: OnlyControlMediaSource) async -> NowPlayingAccess {
        guard let bundleID = await MainActor.run(body: { bundleID(for: source) }),
              let pid = await MainActor.run(body: { runningProcessIdentifier(bundleID: bundleID) })
        else { return .appNotRunning }
        return await Task.detached(priority: .userInitiated) {
            NowPlayingAutomation.access(
                for: NowPlayingAutomation.automationStatus(processIdentifier: pid, askUserIfNeeded: true)
            )
        }.value
    }

    static func openApp(_ source: OnlyControlMediaSource) {
        guard let bundleID = bundleID(for: source),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func snapshot(_ source: OnlyControlMediaSource) -> NowPlayingSnapshot {
        switch source {
        case .appleMusic: appleMusicSnapshot()
        case .spotify: spotifySnapshot()
        case .radio, .backgroundNoise: .idle(source, access: .unavailable)
        }
    }

    // MARK: Apple Music

    private static func appleMusicSnapshot() -> NowPlayingSnapshot {
        let source = OnlyControlMediaSource.appleMusic
        guard let player = AppleMusicSwitch.shared.player else { return .idle(source, access: .unavailable) }
        let access = permission(bundleID: appleMusicBundleID)
        if access == .appNotRunning { return .idle(source, access: .appNotRunning) }
        let granted = access == .granted
        let cached = AppleMusicSwitch.shared.state
        let state = granted ? player.playbackState : cached
        let notified = player.notifiedTrack
        var title = clean(notified?.name)
        var artist = clean(notified?.artist)
        var progress: NowPlayingProgress?
        var artwork: NowPlayingArtwork?
        if granted {
            let app = player.applemusicApp
            let track = app.currentTrack
            title = clean(track?.name) ?? title
            artist = clean(track?.artist) ?? artist
            progress = NowPlayingProgress(
                elapsed: app.playerPosition ?? 0, duration: track?.duration ?? 0, capturedAt: Date()
            )
            let key = "\(title ?? "")|\(artist ?? "")|\(track?.album ?? "")"
            if appleMusicArtwork?.key != key {
                let data = (track?.artworks?().firstObject as? iTunesArtwork)?.rawData
                appleMusicArtwork = CachedArtwork(key: key, artwork: data.map(NowPlayingArtwork.image))
            }
            artwork = appleMusicArtwork?.artwork
        }
        return NowPlayingSnapshot(
            source: source, title: title, subtitle: artist, artwork: artwork,
            isPlaying: isPlaying(state == .stopped ? cached : state), progress: progress,
            commands: granted ? [.playPause, .next, .previous] : [.playPause, .next], access: access
        )
    }

    // MARK: Spotify

    private static func spotifySnapshot() -> NowPlayingSnapshot {
        let source = OnlyControlMediaSource.spotify
        guard let player = SpotifySwitch.shared.player else { return .idle(source, access: .unavailable) }
        let access = permission(bundleID: spotifyBundleID)
        if access == .appNotRunning { return .idle(source, access: .appNotRunning) }
        let granted = access == .granted
        let cached = SpotifySwitch.shared.state
        let state = granted ? player.playbackState : cached
        let notified = player.notifiedTrack
        var title = clean(notified?.name)
        var artist = clean(notified?.artist)
        var progress: NowPlayingProgress?
        var artwork: NowPlayingArtwork?
        if granted {
            let app = player.spotifyApp
            let track = app.currentTrack
            title = clean(track?.name) ?? title
            artist = clean(track?.artist) ?? artist
            // Spotify reports the duration in milliseconds, although its dictionary says seconds.
            progress = NowPlayingProgress(
                elapsed: app.playerPosition ?? 0, duration: Double(track?.duration ?? 0) / 1000, capturedAt: Date()
            )
            artwork = NowPlayingAutomation.spotifyArtworkURL(track?.artworkUrl).map(NowPlayingArtwork.remote)
        }
        return NowPlayingSnapshot(
            source: source, title: title, subtitle: artist, artwork: artwork,
            isPlaying: isPlaying(state == .stopped ? cached : state), progress: progress,
            commands: granted ? [.playPause, .next, .previous] : [.playPause, .next], access: access
        )
    }

    // MARK: Commands

    /// These are user taps, so macOS may show the Automation prompt, as it does for the tiles.
    static func perform(_ command: NowPlayingCommand, source: OnlyControlMediaSource) {
        guard let bundleID = bundleID(for: source),
              runningProcessIdentifier(bundleID: bundleID) != nil else { return }
        switch source {
        case .appleMusic:
            guard let player = AppleMusicSwitch.shared.player else { return }
            switch command {
            case .playPause:
                let state = player.playbackState
                let playing = isPlaying(state == .stopped ? AppleMusicSwitch.shared.state : state)
                if playing {
                    _ = player.pause()
                } else if !player.play() {
                    player.applemusicApp.playpause?()
                }
            case .next: player.nextTrack()
            case .previous: player.previousTrack()
            }
        case .spotify:
            guard let player = SpotifySwitch.shared.player else { return }
            switch command {
            case .playPause:
                let state = player.playbackState
                let playing = isPlaying(state == .stopped ? SpotifySwitch.shared.state : state)
                if playing {
                    _ = player.pause()
                } else if !player.play() {
                    player.spotifyApp.playpause?()
                }
            case .next: player.nextTrack()
            case .previous: player.previousTrack()
            }
        case .radio, .backgroundNoise:
            break
        }
    }

    private static func isPlaying(_ state: MusicPlaybackState) -> Bool { state.isActiveState }

    /// Players briefly report empty names while changing tracks.
    private static func clean(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}
