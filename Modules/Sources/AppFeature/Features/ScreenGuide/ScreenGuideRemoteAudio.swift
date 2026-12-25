import Foundation
import os

/// What the phone has sent of the current utterance. It waits here until the recognizer is ready. In memory only.
final class ScreenGuideRemoteAudio: Sendable {
    static let shared = ScreenGuideRemoteAudio()

    private struct Pipe: Sendable {
        let stream: AsyncStream<Data>
        let continuation: AsyncStream<Data>.Continuation
    }
    private let pipe = OSAllocatedUnfairLock<Pipe?>(initialState: nil)

    /// Forgets the utterance before.
    func begin() {
        let (stream, continuation) = AsyncStream.makeStream(of: Data.self)
        replace(with: Pipe(stream: stream, continuation: continuation))
    }

    func append(_ data: Data) { _ = pipe.withLock { $0 }?.continuation.yield(data) }

    /// No more will come. What is waiting is still delivered.
    func finish() { pipe.withLock { $0 }?.continuation.finish() }

    func discard() { replace(with: nil) }

    /// The current utterance, for one reader. Ends at once when there is none.
    func stream() -> AsyncStream<Data> { pipe.withLock { $0 }?.stream ?? AsyncStream { $0.finish() } }

    private func replace(with new: Pipe?) {
        let old = pipe.withLock { current in defer { current = new }; return current }
        old?.continuation.finish()
    }
}
