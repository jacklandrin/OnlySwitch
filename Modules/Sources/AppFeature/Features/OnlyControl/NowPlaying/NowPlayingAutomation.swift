import ApplicationServices
import Foundation
import OnlyControl

enum NowPlayingAutomation {
    /// `errAEEventWouldRequireUserConsent`, which Swift does not always import as a constant.
    private static let wouldRequireUserConsent: OSStatus = -1744

    static func access(for status: OSStatus) -> NowPlayingAccess {
        switch status {
        case noErr: .granted
        case OSStatus(errAEEventNotPermitted): .denied
        case wouldRequireUserConsent: .notDetermined
        case OSStatus(procNotFound): .appNotRunning
        default: .unavailable
        }
    }

    /// Asks macOS whether the app may send Apple Events to the process. With `askUserIfNeeded` the call
    /// blocks until the user answers the system prompt, so only run it off the main actor.
    nonisolated static func automationStatus(processIdentifier: pid_t, askUserIfNeeded: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(processIdentifier: processIdentifier)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, askUserIfNeeded)
    }

    /// Spotify reports its cover as a URL; only its HTTPS CDN is loaded.
    static func spotifyArtworkURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), host == "scdn.co" || host.hasSuffix(".scdn.co")
        else { return nil }
        return url
    }

    static func noiseSymbol(for track: String) -> String {
        switch track {
        case "White Noise", "Pink Noise", "Brownian": "waveform"
        case "Meadow Birds": "bird"
        case "Forest Walking": "tree"
        case "Soft Rain": "cloud.rain"
        case "Motor Boat": "ferry"
        case "Harbor Wave": "water.waves"
        case "Crowd Urban": "person.3"
        case "Meditation": "figure.mind.and.body"
        case "Fireplace": "flame"
        default: "ear.and.waveform"
        }
    }
}
