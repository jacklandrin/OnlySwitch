import CryptoKit
import Foundation
import ImageIO
import RemoteCore
import UniformTypeIdentifiers

/// Re-encodes artwork into a small image the iPhone can show without fetching anything.
enum RemoteMediaThumbnail {
    static func make(
        from data: Data,
        maxPixelSize: Int = RemoteMediaLimits.maximumArtworkPixelSize,
        maxBytes: Int = RemoteMediaLimits.maximumArtworkBytes
    ) -> Data? {
        guard data.isEmpty == false,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
              ] as CFDictionary)
        else { return nil }
        // PNG keeps transparent favicons; photos usually need JPEG to fit.
        if let png = encode(image, type: .png, quality: nil), png.count <= maxBytes { return png }
        for quality in [0.75, 0.55, 0.35] {
            if let jpeg = encode(image, type: .jpeg, quality: quality), jpeg.count <= maxBytes { return jpeg }
        }
        return nil
    }

    /// 16 hex characters of SHA-256; identifies the thumbnail bytes within a session.
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func encode(_ image: CGImage, type: UTType, quality: Double?) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else { return nil }
        let options = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
