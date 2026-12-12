import Foundation
import RemoteCore

/// What a wide Radio, Apple Music or Spotify module shows. Mirrors OnlyControl's wide player card.
struct RemoteCustomizeMediaPresentation: Equatable, Sendable {
    struct Transport: Equatable, Identifiable, Sendable {
        let command: RemoteMediaCommand
        let title: String
        let symbol: String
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
        transports = [RemoteMediaCommand.previous, .playPause, .next].filter(commands.contains).map {
            Self.transport($0, isPlaying: isPlaying)
        }
        isEnabled = canOperate && tile != nil && media?.access != .appNotRunning
        accessibilityValue = showsStatusBadge ? (tile?.accessibilityValue ?? "") : (subtitle ?? "")
    }

    private static func transport(_ command: RemoteMediaCommand, isPlaying: Bool) -> Transport {
        switch command {
        case .previous: .init(command: command, title: String(localized: "Previous"), symbol: "backward.fill")
        case .next: .init(command: command, title: String(localized: "Next"), symbol: "forward.fill")
        case .playPause:
            isPlaying
                ? .init(command: command, title: String(localized: "Pause"), symbol: "pause.fill")
                : .init(command: command, title: String(localized: "Play"), symbol: "play.fill")
        }
    }
}
