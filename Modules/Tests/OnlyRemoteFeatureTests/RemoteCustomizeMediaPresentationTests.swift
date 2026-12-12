import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeMediaPresentationTests {
    private static let descriptor = RemoteControlDescriptor(
        id: .spotifyPlayer, title: "Spotify", behavior: .player, icon: .systemSymbol("music.note"),
        isAvailable: true, unavailableReason: nil, isDestructive: false, supportsStatus: true, supportsSecondaryInformation: true
    )

    private static func status(isOn: Bool = true, available: Bool = true, secondary: String? = nil,
                               media: RemoteMediaStatus?) -> RemoteControlStatus {
        .init(id: .spotifyPlayer, isAvailable: available, unavailableReason: available ? nil : "Spotify is not running on this Mac",
              isOn: isOn, secondaryInformation: secondary, isProcessing: false, revision: 2,
              updatedAt: .init(timeIntervalSince1970: 2), media: media)
    }

    private static func presentation(
        _ status: RemoteControlStatus?, stale: Bool = false,
        connection: DashboardFeature.ConnectionState = .authenticated, canOperate: Bool = true
    ) -> RemoteCustomizeMediaPresentation {
        let tile = ControlTilePresentation(
            descriptor: descriptor, status: status.map { .init(value: $0, isStale: stale) },
            connectionState: connection, isRequestInFlight: false, actionFailure: nil
        )
        return .init(fallbackTitle: "Spotify", status: status, tile: tile, canOperate: canOperate)
    }

    @Test func playingTrackShowsTitlesAndAdvertisedTransportInOrder() {
        let media = RemoteMediaStatus(title: "Song", subtitle: "Artist", isPlaying: true,
                                      commands: [.next, .playPause, .previous], access: .granted,
                                      artwork: .init(digest: "d", data: Data([1])))
        let presentation = Self.presentation(Self.status(media: media))
        #expect(presentation.title == "Song")
        #expect(presentation.subtitle == "Artist")
        #expect(presentation.artworkData == Data([1]))
        #expect(presentation.transports.map(\.command) == [.previous, .playPause, .next])
        #expect(presentation.transports.map(\.title) == [String(localized: "Previous"), String(localized: "Pause"), String(localized: "Next")])
        #expect(presentation.transports.map(\.symbol) == ["backward.fill", "pause.fill", "forward.fill"])
        #expect(presentation.transports.allSatisfy { $0.isEnabled })
        #expect(presentation.isEnabled)
        #expect(presentation.showsStatusBadge == false)
    }

    @Test func unsupportedCommandsStayVisibleButDisabled() {
        let media = RemoteMediaStatus(title: "Song", subtitle: nil, isPlaying: false, commands: [.playPause, .next],
                                      access: .denied, artwork: nil)
        let presentation = Self.presentation(Self.status(isOn: false, media: media))
        #expect(presentation.transports.map(\.command) == [.previous, .playPause, .next])
        #expect(presentation.transports.map(\.isEnabled) == [false, true, true])
        #expect(presentation.transports[1].title == String(localized: "Play"))
        #expect(presentation.subtitle == nil)
    }

    @Test func noTrackFallsBackToControlTitleAndNotPlaying() {
        let media = RemoteMediaStatus(title: nil, subtitle: nil, isPlaying: false, commands: [.playPause],
                                      access: .notRequired, artwork: nil)
        let presentation = Self.presentation(Self.status(isOn: false, media: media))
        #expect(presentation.title == "Spotify")
        #expect(presentation.subtitle == String(localized: "Not Playing"))
    }

    @Test func notRunningPlayerIsDisabledWithoutTransport() {
        let presentation = Self.presentation(Self.status(isOn: false, available: false,
            media: .init(title: nil, subtitle: nil, isPlaying: false, commands: [], access: .appNotRunning, artwork: nil)),
            canOperate: false)
        #expect(presentation.subtitle == String(localized: "Not Running"))
        #expect(presentation.transports.map(\.command) == [.previous, .playPause, .next])
        #expect(presentation.transports.allSatisfy { $0.isEnabled == false })
        #expect(presentation.isEnabled == false)
        #expect(presentation.showsStatusBadge == false)
    }

    @Test func olderMacShowsSecondaryInformationAndEnablesOnlyPlayPause() {
        let presentation = Self.presentation(Self.status(isOn: false, secondary: "Jazz FM", media: nil))
        #expect(presentation.title == "Spotify")
        #expect(presentation.subtitle == "Jazz FM")
        #expect(presentation.isPlaying == false)
        #expect(presentation.transports.map(\.command) == [.previous, .playPause, .next])
        #expect(presentation.transports.map(\.isEnabled) == [false, true, false])
        #expect(presentation.transports[1].title == String(localized: "Play"))
        #expect(Self.presentation(Self.status(isOn: false, secondary: "", media: nil)).subtitle == nil)
    }

    @Test func staleOfflineOrMissingStateShowsTheStatusBadge() {
        let media = RemoteMediaStatus(title: "Song", subtitle: "Artist", isPlaying: true, commands: [.playPause],
                                      access: .granted, artwork: nil)
        let stale = Self.presentation(Self.status(media: media), stale: true, canOperate: false)
        #expect(stale.showsStatusBadge)
        #expect(stale.subtitle == nil)
        #expect(stale.isEnabled == false)
        #expect(stale.accessibilityValue == stale.tile?.accessibilityValue)
        #expect(Self.presentation(Self.status(media: media), connection: .offline(nil), canOperate: false).showsStatusBadge)

        let missing = RemoteCustomizeMediaPresentation(fallbackTitle: "Radio Player", status: nil, tile: nil, canOperate: false)
        #expect(missing.subtitle == String(localized: "Unavailable"))
        #expect(missing.transports.map(\.command) == [.previous, .playPause, .next])
        #expect(missing.transports.allSatisfy { $0.isEnabled == false })
        #expect(missing.isEnabled == false)
    }
}
