import AppKit
import DesktopPet

extension DesktopPetPlaybackClient {
    static let appLive = Self(
        statuses: {
            var statuses: [DesktopPetPlaybackSource: DesktopPetPlaybackStatus] = [:]
            if let player = AppleMusicSwitch.shared.player {
                statuses[.appleMusic] = status(
                    bundleID: appleMusicBundleID,
                    readings: appleMusicReadings,
                    notificationCount: player.notificationCount,
                    cachedState: AppleMusicSwitch.shared.state,
                    currentState: { player.playbackState }
                )
            }
            if let player = SpotifySwitch.shared.player {
                statuses[.spotify] = status(
                    bundleID: spotifyBundleID,
                    readings: spotifyReadings,
                    notificationCount: player.notificationCount,
                    cachedState: SpotifySwitch.shared.state,
                    currentState: { player.playbackState }
                )
            }
            if Preferences.shared.radioEnable,
               RadioStationSwitch.shared.radio.isPlaying {
                statuses[.radio] = .playing
            }
            return statuses
        },
        nowPlaying: { source in
            switch source {
            case .appleMusic:
                guard let player = AppleMusicSwitch.shared.player else { return nil }
                return track(
                    bundleID: appleMusicBundleID,
                    readings: appleMusicReadings,
                    notificationCount: player.notificationCount,
                    notified: player.notifiedTrack,
                    current: {
                        let track = player.applemusicApp.currentTrack
                        return (track?.name, track?.artist)
                    }
                )
            case .spotify:
                guard let player = SpotifySwitch.shared.player else { return nil }
                return track(
                    bundleID: spotifyBundleID,
                    readings: spotifyReadings,
                    notificationCount: player.notificationCount,
                    notified: player.notifiedTrack,
                    current: {
                        let track = player.spotifyApp.currentTrack
                        return (track?.name, track?.artist)
                    }
                )
            case .radio:
                guard Preferences.shared.radioEnable else { return nil }
                let item = RadioStationSwitch.shared.radio.item
                return .radio(stationName: item.title, streamInfo: item.streamInfo)
            }
        },
        next: { source in
            switch source {
            case .appleMusic:
                guard isRunning(bundleID: appleMusicBundleID) else { return }
                appleMusicReadings.invalidate()
                AppleMusicSwitch.shared.player?.nextTrack()
            case .spotify:
                guard isRunning(bundleID: spotifyBundleID) else { return }
                spotifyReadings.invalidate()
                SpotifySwitch.shared.player?.nextTrack()
            case .radio:
                guard Preferences.shared.radioEnable else { return }
                RadioStationSwitch.shared.radio.next()
            }
        },
        play: { source in
            switch source {
            case .appleMusic:
                guard isRunning(bundleID: appleMusicBundleID) else { return }
                appleMusicReadings.invalidate()
                _ = AppleMusicSwitch.shared.player?.play()
            case .spotify:
                guard isRunning(bundleID: spotifyBundleID) else { return }
                spotifyReadings.invalidate()
                _ = SpotifySwitch.shared.player?.play()
            case .radio:
                guard Preferences.shared.radioEnable else { return }
                RadioStationSwitch.shared.radio.play()
            }
        },
        pause: { source in
            switch source {
            case .appleMusic:
                guard isRunning(bundleID: appleMusicBundleID) else { return }
                appleMusicReadings.invalidate()
                _ = AppleMusicSwitch.shared.player?.pause()
            case .spotify:
                guard isRunning(bundleID: spotifyBundleID) else { return }
                spotifyReadings.invalidate()
                _ = SpotifySwitch.shared.player?.pause()
            case .radio:
                RadioStationSwitch.shared.radio.pause()
            }
        },
        open: { source in
            switch source {
            case .appleMusic:
                openApplication(bundleID: appleMusicBundleID)
            case .spotify:
                openApplication(bundleID: spotifyBundleID)
            case .radio:
                break
            }
        }
    )

    private static let appleMusicBundleID = "com.apple.Music"
    private static let spotifyBundleID = "com.spotify.client"
    @MainActor private static let appleMusicReadings = PlayerReadings()
    @MainActor private static let spotifyReadings = PlayerReadings()

    @MainActor
    private final class PlayerReadings {
        typealias Track = (name: String?, artist: String?)

        /// `nil` without Automation permission.
        let state = PlayerReadingCache<MusicPlaybackState?>()
        let track = PlayerReadingCache<Track?>()

        func invalidate() {
            state.invalidate()
            track.invalidate()
        }
    }

    /// Commands must never launch a player that was quit after the controls appeared.
    @MainActor
    private static func isRunning(bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    @MainActor
    private static func openApplication(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Polling must never launch a player or ask for Automation permission.
    /// Distributed playback notifications remain usable before permission is granted.
    @MainActor
    private static func status(
        bundleID: String,
        readings: PlayerReadings,
        notificationCount: Int,
        cachedState: MusicPlaybackState,
        currentState: () -> MusicPlaybackState
    ) -> DesktopPetPlaybackStatus? {
        guard let processIdentifier = processIdentifier(bundleID: bundleID) else { return nil }
        let state = readings.state.value(
            for: .init(processIdentifier: processIdentifier, notificationCount: notificationCount),
            isReliable: { $0 != nil && $0 != .stopped }
        ) {
            canAutomate(processIdentifier: processIdentifier) ? currentState() : nil
        } ?? .stopped
        // An Apple Event can fail even with permission, so a stopped reply falls back to
        // the state from playback notifications.
        switch state == .stopped ? cachedState : state {
        case .playing, .fastForwarding, .rewinding, .reposition:
            return .playing
        case .paused:
            return .paused
        case .stopped:
            return nil
        }
    }

    @MainActor
    private static func track(
        bundleID: String,
        readings: PlayerReadings,
        notificationCount: Int,
        notified: (name: String?, artist: String?)?,
        current: () -> (name: String?, artist: String?)
    ) -> DesktopPetNowPlaying? {
        guard let processIdentifier = processIdentifier(bundleID: bundleID) else { return nil }
        let nowPlaying = { (track: (name: String?, artist: String?)?) in
            track.flatMap { DesktopPetNowPlaying.track(name: $0.name, artist: $0.artist) }
        }
        let track = readings.track.value(
            for: .init(processIdentifier: processIdentifier, notificationCount: notificationCount),
            isReliable: { nowPlaying($0) != nil }
        ) {
            canAutomate(processIdentifier: processIdentifier) ? current() : nil
        }
        // Players can briefly report an empty current track, e.g. while changing tracks.
        return nowPlaying(track) ?? nowPlaying(notified)
    }

    /// `nil` when the player is not running.
    @MainActor
    private static func processIdentifier(bundleID: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }

    /// Never prompts for Automation permission. Check right before every read: without permission, the read
    /// itself would prompt.
    @MainActor
    private static func canAutomate(processIdentifier: pid_t) -> Bool {
        NowPlayingAutomation.automationStatus(processIdentifier: processIdentifier, askUserIfNeeded: false) == noErr
    }
}
