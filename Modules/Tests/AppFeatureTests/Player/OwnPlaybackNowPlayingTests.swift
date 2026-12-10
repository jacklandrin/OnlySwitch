import AppKit
import MediaPlayer
import Testing
@testable import AppFeature

@MainActor
struct OwnPlaybackNowPlayingTests {
    @Test func artworkCallbackCanRunOnBackgroundQueue() async throws {
        let context = try #require(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let bitmap = try #require(context.makeImage())
        let size = CGSize(width: 100, height: 100)
        let callback = OwnPlaybackNowPlaying.artworkRequestHandler(image: bitmap, size: size)

        let renderedSize: CGSize = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                #expect(!Thread.isMainThread)
                let first = callback(size)
                let second = callback(CGSize(width: 50, height: 50))
                #expect(first !== second)
                #expect(first.tiffRepresentation != nil)
                #expect(second.size == size)
                let artwork = MPMediaItemArtwork(boundsSize: size, requestHandler: callback)
                continuation.resume(returning: artwork.image(at: size)?.size ?? .zero)
            }
        }

        #expect(renderedSize == size)
    }

    @Test(arguments: [OwnPlaybackRemoteCommand.play, .pause, .toggle, .next, .previous])
    func remoteCommandCallbackHopsToMainActor(_ intent: OwnPlaybackRemoteCommand) async throws {
        let (received, continuation) = AsyncStream<OwnPlaybackRemoteCommand>.makeStream()
        let callback = OwnPlaybackNowPlaying.remoteCommandHandler(for: intent) { command in
            MainActor.assertIsolated()
            continuation.yield(command)
            continuation.finish()
        }

        let status: Int = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                #expect(!Thread.isMainThread)
                // MediaPlayer events cannot be initialized externally; the callback ignores them.
                continuation.resume(returning: callback(nil).rawValue)
            }
        }

        #expect(status == MPRemoteCommandHandlerStatus.success.rawValue)
        var iterator = received.makeAsyncIterator()
        #expect(await iterator.next() == intent)
        #expect(await iterator.next() == nil)
    }
}
