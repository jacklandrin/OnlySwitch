import Foundation
import Testing
@testable import RemoteCore

struct RemoteMediaContractTests {
    private static let artworkBytes = Data(repeating: 7, count: 64)

    private static func media(artwork: RemoteMediaArtwork? = .init(digest: "abc", data: artworkBytes)) -> RemoteMediaStatus {
        .init(title: "Song", subtitle: "Artist", isPlaying: true,
              commands: [.playPause, .next], access: .granted, artwork: artwork)
    }

    private static func status(media: RemoteMediaStatus?, revision: UInt64 = 5) -> RemoteControlStatus {
        .init(id: .spotifyPlayer, isAvailable: true, unavailableReason: nil, isOn: true,
              secondaryInformation: "", isProcessing: false, revision: revision,
              updatedAt: Date(timeIntervalSince1970: 1_800_000_000), media: media)
    }

    @Test func protocolOneThirteenEnablesMediaRemote() {
        #expect(RemoteProtocolVersion.current == .init(major: 1, minor: 13))
        #expect(RemoteProtocolVersion(major: 1, minor: 12).supportsMediaRemote == false)
        #expect(RemoteProtocolVersion(major: 1, minor: 13).supportsMediaRemote)
    }

    @Test func mediaPlayerIDsAreTheThreeBuiltIns() {
        #expect(RemoteControlID.mediaPlayers.map(\.value) == ["8192", "33554432", "16777216"])
        #expect(RemoteControlID.mediaPlayers.allSatisfy { $0.kind == .builtIn && $0.isMediaPlayer })
        #expect(RemoteControlID(kind: .builtIn, value: "536870912").isMediaPlayer == false)   // Background Noises
        #expect(RemoteControlID(kind: .shortcut, value: "8192").isMediaPlayer == false)
    }

    @Test func statusWithMediaRoundTrips() throws {
        let status = Self.status(media: Self.media())
        let decoded = try JSONDecoder().decode(RemoteControlStatus.self, from: JSONEncoder().encode(status))
        #expect(decoded == status)
        let message = RemoteMessage.statusChanged(status)
        #expect(try JSONDecoder().decode(RemoteMessage.self, from: JSONEncoder().encode(message)) == message)
    }

    @Test func legacyStatusPayloadDecodesWithoutMedia() throws {
        let json = #"{"id":{"kind":"builtIn","value":"8192"},"isAvailable":true,"isOn":false,"#
            + #""secondaryInformation":"Jazz","isProcessing":false,"revision":3,"updatedAt":0}"#
        let decoded = try JSONDecoder().decode(RemoteControlStatus.self, from: Data(json.utf8))
        #expect(decoded.media == nil)
        #expect(decoded.secondaryInformation == "Jazz")
    }

    @Test func unknownCommandsAndAccessFromANewerMacAreTolerated() throws {
        let json = #"{"title":"  ","subtitle":"Artist","isPlaying":true,"commands":["next","shuffle"],"access":"future"}"#
        let decoded = try JSONDecoder().decode(RemoteMediaStatus.self, from: Data(json.utf8))
        #expect(decoded.title == nil)                 // blank text is dropped
        #expect(decoded.commands == [.next])
        #expect(decoded.access == .unavailable)
        #expect(decoded.artwork == nil)
    }

    @Test func limitsAreEnforcedOnInitAndDecode() throws {
        let long = String(repeating: "x", count: 500)
        let media = RemoteMediaStatus(title: long, subtitle: nil, isPlaying: false, commands: [], access: .notRequired,
                                      artwork: .init(digest: String(repeating: "d", count: 100),
                                                     data: Data(count: RemoteMediaLimits.maximumArtworkBytes + 1)))
        #expect(media.title?.count == RemoteMediaLimits.maximumTextLength)
        #expect(media.artwork?.digest.count == RemoteMediaLimits.maximumDigestLength)
        #expect(media.artwork?.data == nil)
        let oversized = #"{"digest":"a","data":""# + Data(count: RemoteMediaLimits.maximumArtworkBytes + 1).base64EncodedString() + #""}"#
        #expect(try JSONDecoder().decode(RemoteMediaArtwork.self, from: Data(oversized.utf8)).data == nil)
    }

    @Test func commandsEncodeInStableOrder() throws {
        let media = RemoteMediaStatus(title: nil, subtitle: nil, isPlaying: false,
                                      commands: [.next, .previous, .playPause], access: .granted, artwork: nil)
        let json = String(decoding: try JSONEncoder().encode(media), as: UTF8.self)
        #expect(json.contains(#""commands":["playPause","next","previous"]"#))
    }

    @Test func mediaActionRoundTripsAndIsVersionGated() throws {
        for command in RemoteMediaCommand.allCases {
            let action = RemoteControlAction.media(command)
            #expect(try JSONDecoder().decode(RemoteControlAction.self, from: JSONEncoder().encode(action)) == action)
            #expect(action.isSupported(by: .init(major: 1, minor: 12)) == false)
            #expect(action.isSupported(by: .init(major: 1, minor: 13)))
        }
        #expect(RemoteControlAction.setState(true).isSupported(by: .init(major: 1, minor: 0)))
        #expect(RemoteControlAction.trigger.isSupported(by: .init(major: 1, minor: 0)))
        let json = String(decoding: try JSONEncoder().encode(RemoteControlAction.media(.next)), as: UTF8.self)
        #expect(json.contains(#""type":"media""#) && json.contains(#""value":"next""#))
    }

    @Test func restoringArtworkCopiesBytesOnlyForTheSameDigest() {
        let full = Self.status(media: Self.media(), revision: 1)
        let digestOnly = Self.status(media: Self.media(artwork: .init(digest: "abc", data: nil)), revision: 2)
        #expect(digestOnly.restoringArtwork(from: full).media?.artwork?.data == Self.artworkBytes)
        #expect(digestOnly.restoringArtwork(from: full).revision == 2)

        let changed = Self.status(media: Self.media(artwork: .init(digest: "new", data: nil)), revision: 3)
        #expect(changed.restoringArtwork(from: full).media?.artwork?.data == nil)
        #expect(digestOnly.restoringArtwork(from: nil) == digestOnly)
        let newBytes = Self.status(media: Self.media(artwork: .init(digest: "abc", data: Data([1]))), revision: 4)
        #expect(newBytes.restoringArtwork(from: full).media?.artwork?.data == Data([1]))   // incoming bytes win
    }
}
