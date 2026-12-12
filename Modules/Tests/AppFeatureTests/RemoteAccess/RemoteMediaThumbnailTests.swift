import CoreGraphics
import Foundation
import ImageIO
import RemoteCore
import Testing
import UniformTypeIdentifiers
@testable import AppFeature

struct RemoteMediaThumbnailTests {
    /// Encodes a `width`×`height` image; `noise` fills it with random pixels (worst case for compression).
    private static func png(width: Int, height: Int, noise: Bool = false) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if noise, let buffer = context.data?.assumingMemoryBound(to: UInt8.self) {
            for index in 0..<(context.bytesPerRow * height) { buffer[index] = UInt8.random(in: 0...255) }
        } else {
            context.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private static func pixelSize(_ data: Data) throws -> (Int, Int) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (image.width, image.height)
    }

    @Test func largeImageIsScaledToTheLongestSideLimit() throws {
        let thumbnail = try #require(RemoteMediaThumbnail.make(from: try Self.png(width: 600, height: 300)))
        let (width, height) = try Self.pixelSize(thumbnail)
        #expect(max(width, height) == RemoteMediaLimits.maximumArtworkPixelSize)
        #expect(thumbnail.count <= RemoteMediaLimits.maximumArtworkBytes)
    }

    @Test func noisyImageStillFitsTheByteLimit() throws {
        let thumbnail = try #require(RemoteMediaThumbnail.make(from: try Self.png(width: 1_000, height: 1_000, noise: true)))
        #expect(thumbnail.count <= RemoteMediaLimits.maximumArtworkBytes)
    }

    @Test func undecodableOrUnfittableInputProducesNothing() throws {
        #expect(RemoteMediaThumbnail.make(from: Data("not an image".utf8)) == nil)
        #expect(RemoteMediaThumbnail.make(from: Data()) == nil)
        #expect(RemoteMediaThumbnail.make(from: try Self.png(width: 200, height: 200, noise: true), maxBytes: 16) == nil)
    }

    @Test func digestIsStableShortHex() {
        let digest = RemoteMediaThumbnail.digest(Data([1, 2, 3]))
        #expect(digest == RemoteMediaThumbnail.digest(Data([1, 2, 3])))
        #expect(digest != RemoteMediaThumbnail.digest(Data([1, 2, 4])))
        #expect(digest.count == 16)
        #expect(digest.allSatisfy { $0.isHexDigit })
    }
}
