import Foundation

public struct RemoteControlStatus: Codable, Equatable, Identifiable, Sendable {
    public let id: RemoteControlID
    public let isAvailable: Bool
    public let unavailableReason: String?
    public let isOn: Bool?
    public let secondaryInformation: String?
    public let isProcessing: Bool
    public let revision: UInt64
    public let updatedAt: Date
    public let media: RemoteMediaStatus?

    public init(
        id: RemoteControlID,
        isAvailable: Bool,
        unavailableReason: String?,
        isOn: Bool?,
        secondaryInformation: String?,
        isProcessing: Bool,
        revision: UInt64,
        updatedAt: Date,
        media: RemoteMediaStatus? = nil
    ) {
        self.id = id
        self.isAvailable = isAvailable
        self.unavailableReason = unavailableReason
        self.isOn = isOn
        self.secondaryInformation = secondaryInformation
        self.isProcessing = isProcessing
        self.revision = revision
        self.updatedAt = updatedAt
        self.media = media
    }
}

public extension RemoteControlStatus {
    func replacingMedia(_ media: RemoteMediaStatus?) -> Self {
        .init(id: id, isAvailable: isAvailable, unavailableReason: unavailableReason, isOn: isOn,
              secondaryInformation: secondaryInformation, isProcessing: isProcessing,
              revision: revision, updatedAt: updatedAt, media: media)
    }

    /// The Mac omits artwork bytes it already sent in this session; reuse the previous bytes for the same digest.
    func restoringArtwork(from previous: RemoteControlStatus?) -> Self {
        guard let media, let artwork = media.artwork, artwork.data == nil,
              let previousArtwork = previous?.media?.artwork, previousArtwork.digest == artwork.digest,
              let data = previousArtwork.data else { return self }
        return replacingMedia(media.replacingArtwork(.init(digest: artwork.digest, data: data)))
    }
}
