import Foundation
import RemoteCore

/// What a wide Radio, Apple Music, Spotify or Back Noises module shows. Mirrors OnlyControl's wide player card.
struct RemoteCustomizeMediaPresentation: Equatable, Sendable {
    struct Transport: Equatable, Identifiable, Sendable {
        let command: RemoteMediaCommand
        let title: String
        let symbol: String
        /// Previous and next are always shown, like OnlyControl; a command the Mac does not offer is dimmed.
        let isEnabled: Bool
        var id: RemoteMediaCommand { command }
    }

    let title: String
    let subtitle: String?
    let artworkData: Data?
    let isPlaying: Bool
    let transports: [Transport]
    let isEnabled: Bool
    /// Offline, stale, working, failed or unavailable: show the shared tile badge instead of the subtitle.
    let showsStatusBadge: Bool
    let tile: ControlTilePresentation?
    let accessibilityValue: String

    init(fallbackTitle: String, status: RemoteControlStatus?, tile: ControlTilePresentation?, canOperate: Bool) {
        let media = status?.media
        title = media?.title ?? fallbackTitle
        artworkData = media?.artwork?.data
        isPlaying = media?.isPlaying ?? (status?.isOn == true)
        self.tile = tile

        let subtitle: String?
        if tile == nil {
            subtitle = String(localized: "Unavailable")
            showsStatusBadge = false
        } else if media?.access == .appNotRunning {
            subtitle = String(localized: "Not Running")
            showsStatusBadge = false
        } else if let tile, tile.visualState != .on, tile.visualState != .off {
            subtitle = nil
            showsStatusBadge = true
        } else if let media {
            subtitle = media.subtitle ?? (media.title == nil ? String(localized: "Not Playing") : nil)
            showsStatusBadge = false
        } else {
            subtitle = status?.secondaryInformation.flatMap { $0.isEmpty ? nil : $0 }
            showsStatusBadge = false
        }
        self.subtitle = subtitle

        // An older Mac (no `media`) supports play/pause only, through the existing toggle.
        let commands = media?.commands ?? [.playPause]
        let isPlaying = isPlaying
        let isEnabled = canOperate && tile != nil && media?.access != .appNotRunning
        self.isEnabled = isEnabled
        transports = [RemoteMediaCommand.previous, .playPause, .next].map {
            Self.transport($0, isPlaying: isPlaying, isEnabled: isEnabled && commands.contains($0))
        }
        accessibilityValue = showsStatusBadge ? (tile?.accessibilityValue ?? "") : (subtitle ?? "")
    }

    private static func transport(_ command: RemoteMediaCommand, isPlaying: Bool, isEnabled: Bool) -> Transport {
        let (title, symbol): (String, String) = switch command {
        case .previous: (String(localized: "Previous"), "backward.fill")
        case .next: (String(localized: "Next"), "forward.fill")
        case .playPause:
            isPlaying ? (String(localized: "Pause"), "pause.fill") : (String(localized: "Play"), "play.fill")
        }
        return .init(command: command, title: title, symbol: symbol, isEnabled: isEnabled)
    }
}
