import RemoteCore

/// Per-session shaping of control statuses: peers below 1.13 never see `media`, and artwork bytes
/// go to a session only once per digest (the iPhone restores them with `restoringArtwork(from:)`).
struct RemoteMediaStatusDelivery: Sendable {
    private var sentArtworkDigests: [RemoteControlID: String] = [:]

    mutating func prepare(_ status: RemoteControlStatus, supportsMedia: Bool) -> RemoteControlStatus {
        guard let media = status.media else { return status }
        guard supportsMedia else { return status.replacingMedia(nil) }
        guard let artwork = media.artwork, artwork.data != nil else {
            if media.artwork == nil { sentArtworkDigests[status.id] = nil }
            return status
        }
        if sentArtworkDigests[status.id] == artwork.digest {
            return status.replacingMedia(media.replacingArtwork(artwork.withoutData))
        }
        sentArtworkDigests[status.id] = artwork.digest
        return status
    }

    mutating func retain(_ ids: Set<RemoteControlID>) {
        sentArtworkDigests = sentArtworkDigests.filter { ids.contains($0.key) }
    }
}
