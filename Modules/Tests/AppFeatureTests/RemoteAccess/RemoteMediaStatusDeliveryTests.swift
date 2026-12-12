import Foundation
import RemoteCore
import Testing
@testable import AppFeature

struct RemoteMediaStatusDeliveryTests {
    private static func status(_ id: RemoteControlID = .radioPlayer, digest: String?, data: Data? = Data([1, 2])) -> RemoteControlStatus {
        let artwork = digest.map { RemoteMediaArtwork(digest: $0, data: data) }
        return RemoteControlStatus(
            id: id, isAvailable: true, unavailableReason: nil, isOn: true, secondaryInformation: "Jazz",
            isProcessing: false, revision: 1, updatedAt: .init(timeIntervalSince1970: 0),
            media: .init(title: "Jazz", subtitle: nil, isPlaying: true, commands: [.playPause], access: .notRequired, artwork: artwork)
        )
    }

    @Test func legacyPeersNeverReceiveMedia() {
        var delivery = RemoteMediaStatusDelivery()
        let prepared = delivery.prepare(Self.status(digest: "a"), supportsMedia: false)
        #expect(prepared.media == nil)
        #expect(prepared.secondaryInformation == "Jazz")
    }

    @Test func artworkBytesAreSentOncePerDigest() {
        var delivery = RemoteMediaStatusDelivery()
        #expect(delivery.prepare(Self.status(digest: "a"), supportsMedia: true).media?.artwork?.data == Data([1, 2]))
        let repeated = delivery.prepare(Self.status(digest: "a"), supportsMedia: true)
        #expect(repeated.media?.artwork == RemoteMediaArtwork(digest: "a", data: nil))
        #expect(repeated.media?.title == "Jazz")
        #expect(delivery.prepare(Self.status(digest: "b"), supportsMedia: true).media?.artwork?.data == Data([1, 2]))
    }

    @Test func artworkLossOrUnsubscribeForgetsTheDigest() {
        var delivery = RemoteMediaStatusDelivery()
        _ = delivery.prepare(Self.status(digest: "a"), supportsMedia: true)
        _ = delivery.prepare(Self.status(digest: nil), supportsMedia: true)
        #expect(delivery.prepare(Self.status(digest: "a"), supportsMedia: true).media?.artwork?.data != nil)

        _ = delivery.prepare(Self.status(.spotifyPlayer, digest: "s"), supportsMedia: true)
        delivery.retain([.radioPlayer])
        #expect(delivery.prepare(Self.status(.spotifyPlayer, digest: "s"), supportsMedia: true).media?.artwork?.data != nil)
        #expect(delivery.prepare(Self.status(digest: "a"), supportsMedia: true).media?.artwork?.data == nil)
    }

    @Test func idsAreTrackedIndependently() {
        var delivery = RemoteMediaStatusDelivery()
        _ = delivery.prepare(Self.status(.radioPlayer, digest: "x"), supportsMedia: true)
        #expect(delivery.prepare(Self.status(.spotifyPlayer, digest: "x"), supportsMedia: true).media?.artwork?.data != nil)
    }
}
