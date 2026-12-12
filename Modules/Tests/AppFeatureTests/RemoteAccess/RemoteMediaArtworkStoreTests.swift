import CoreGraphics
import Foundation
import ImageIO
import OnlyControl
import RemoteCore
import Testing
import UniformTypeIdentifiers
@testable import AppFeature

struct RemoteMediaArtworkStoreTests {
    private actor FetchLog {
        private(set) var urls: [URL] = []
        func record(_ url: URL) { urls.append(url) }
    }

    private static func png() throws -> Data {
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    @Test func localImageDataBecomesAThumbnailWithDigest() async throws {
        let store = RemoteMediaArtworkStore(fetch: { _ in Issue.record("must not fetch"); return Data() })
        let artwork = try #require(await store.artwork(for: .image(try Self.png())))
        let data = try #require(artwork.data)
        #expect(artwork.digest == RemoteMediaThumbnail.digest(data))
        #expect(await store.artwork(for: .image(try Self.png())) == artwork)
    }

    @Test func symbolsNilAndInsecureURLsNeverFetch() async {
        let log = FetchLog()
        let store = RemoteMediaArtworkStore(fetch: { url in await log.record(url); return Data() })
        #expect(await store.artwork(for: nil) == nil)
        #expect(await store.artwork(for: .symbol("radio")) == nil)
        #expect(await store.artwork(for: .remote(URL(string: "http://radio.example/icon.png")!)) == nil)
        #expect(await store.artwork(for: .remote(URL(string: "file:///etc/hosts")!)) == nil)
        await store.waitForPendingFetches()
        #expect(await log.urls.isEmpty)
    }

    @Test func httpsArtworkIsFetchedOnceWithoutBlockingThePoll() async throws {
        let log = FetchLog()
        let image = try Self.png()
        let url = URL(string: "https://i.scdn.co/image/abc")!
        let store = RemoteMediaArtworkStore(fetch: { url in await log.record(url); return image })
        #expect(await store.artwork(for: .remote(url)) == nil)   // first poll: fetch starts in the background
        await store.waitForPendingFetches()
        let artwork = try #require(await store.artwork(for: .remote(url)))
        #expect(artwork.data != nil)
        #expect(await store.artwork(for: .remote(url)) == artwork)
        #expect(await log.urls == [url])
    }

    @Test func failedAndOversizedDownloadsAreCachedAsMissing() async {
        let log = FetchLog()
        let failing = URL(string: "https://example.com/missing.png")!
        let huge = URL(string: "https://example.com/huge.png")!
        let store = RemoteMediaArtworkStore(fetch: { url in
            await log.record(url)
            if url == failing { throw URLError(.badServerResponse) }
            return Data(count: RemoteMediaArtworkStore.maximumDownloadBytes + 1)
        })
        for url in [failing, huge] {
            #expect(await store.artwork(for: .remote(url)) == nil)
            await store.waitForPendingFetches()
            #expect(await store.artwork(for: .remote(url)) == nil)
        }
        #expect(await log.urls == [failing, huge])   // not retried every poll
    }

    @Test func cacheIsBounded() async throws {
        let image = try Self.png()
        let store = RemoteMediaArtworkStore(fetch: { _ in image })
        for index in 0...RemoteMediaArtworkStore.capacity {
            _ = await store.artwork(for: .remote(URL(string: "https://example.com/\(index).png")!))
            await store.waitForPendingFetches()
        }
        #expect(await store.cachedEntryCount == RemoteMediaArtworkStore.capacity)
    }
}
