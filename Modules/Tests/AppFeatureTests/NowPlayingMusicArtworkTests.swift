import AppKit
import Testing
@testable import AppFeature

/// Stands in for Music's scripting object, which can answer with anything.
private final class FakeArtwork: NSObject {
    private let answer: NSObject?
    init(_ answer: NSObject?) { self.answer = answer }
    @objc func rawData() -> NSObject? { answer }
}

/// What Music really answers with: a reference to the cover.
private final class FakeReference: NSObject {
    var target: NSObject?
    @objc func get() -> NSObject? { target }
}

struct NowPlayingMusicArtworkTests {
    private static func picture() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    @Test func dataIsUsedAsItIs() {
        #expect(NowPlayingMusicArtwork.data(of: FakeArtwork(Data([1, 2]) as NSData)) == Data([1, 2]))
    }

    @Test func aPictureInADescriptorIsTakenOut() throws {
        let picture = try Self.picture()
        let descriptor = try #require(NSAppleEventDescriptor(descriptorType: 0x7464_7461, data: picture))
        #expect(NowPlayingMusicArtwork.data(of: FakeArtwork(descriptor)) == picture)
    }

    @Test func aReferenceIsResolved() throws {
        let picture = try Self.picture()
        func read(_ target: NSObject?) -> Data? {
            let reference = FakeReference()
            reference.target = target
            return NowPlayingMusicArtwork.data(of: FakeArtwork(reference))
        }
        #expect(read(NSAppleEventDescriptor(descriptorType: 0x7464_7461, data: picture)) == picture)
        #expect(read(picture as NSData) == picture)
        let image = try #require(NSImage(data: picture))
        #expect(read(image).flatMap(NSImage.init(data:)) != nil)
        #expect(read(nil) == nil)
        #expect(read(FakeReference()) == nil)
    }

    /// Anything that is no picture is no cover, and raises nothing.
    @Test func anythingElseIsNoPicture() {
        let others: [NSObject?] = [
            NSAppleEventDescriptor(typeCode: 0x6D73_6E67), NSAppleEventDescriptor.null(), NSObject(), "text" as NSString, NSNull(), NSData(), nil,
        ]
        for other in others { #expect(NowPlayingMusicArtwork.data(of: FakeArtwork(other)) == nil) }
        #expect(NowPlayingMusicArtwork.data(of: NSObject()) == nil)
        #expect(NowPlayingMusicArtwork.data(of: nil) == nil)
    }

    @Test func aMissingCoverIsAskedForAFewTimesOnly() {
        var cache = NowPlayingMusicArtwork.Cache()
        var reads = 0
        for _ in 0..<6 { #expect(cache.data(for: "A") { reads += 1; return nil } == nil) }
        #expect(reads == NowPlayingMusicArtwork.maximumAttempts)
        // A new track begins anew, and a cover that was found is kept.
        #expect(cache.data(for: "B") { nil } == nil)
        for _ in 0..<3 { #expect(cache.data(for: "B") { reads += 1; return Data([1]) } == Data([1])) }
        #expect(reads == NowPlayingMusicArtwork.maximumAttempts + 1)
    }
}
