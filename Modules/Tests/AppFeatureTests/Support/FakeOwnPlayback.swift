import AudioVisualizer
import Foundation
@testable import AppFeature

/// An `OwnPlaybackClient` whose snapshots are published by the test.
@MainActor
final class FakeOwnPlayback {
    private(set) var requests: [OwnPlaybackRequest] = []
    private(set) var stopCount = 0
    private(set) var current: OwnPlaybackSnapshot = .idle
    private var continuations: [AsyncStream<OwnPlaybackSnapshot>.Continuation] = []

    var client: OwnPlaybackClient {
        OwnPlaybackClient(
            play: { [self] request in
                requests.append(request)
                publish(OwnPlaybackSnapshot(owner: request.owner, title: request.title, phase: .connecting,
                                            trackInfo: "", analysisAvailable: false))
            },
            stop: { [self] in
                stopCount += 1
                publish(.idle)
            },
            snapshot: { [self] in current },
            snapshots: { [self] in
                let (stream, continuation) = AsyncStream.makeStream(of: OwnPlaybackSnapshot.self,
                                                                    bufferingPolicy: .bufferingNewest(1))
                continuation.yield(current)
                continuations.append(continuation)
                return stream
            },
            spectrum: { AsyncStream { $0.finish() } }
        )
    }

    var hasSubscribers: Bool { !continuations.isEmpty }

    func publish(_ snapshot: OwnPlaybackSnapshot) {
        current = snapshot
        for continuation in continuations { continuation.yield(snapshot) }
    }

    func finish() {
        for continuation in continuations { continuation.finish() }
        continuations.removeAll()
    }
}
