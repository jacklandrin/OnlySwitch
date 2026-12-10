import AudioVisualizer
import Dependencies
import Foundation

/// The seam radio, background noise and the visualizer use to reach playback. Tests substitute it.
struct OwnPlaybackClient: Sendable {
    var play: @Sendable @MainActor (OwnPlaybackRequest) -> Void
    var stop: @Sendable @MainActor () -> Void
    var snapshot: @Sendable @MainActor () -> OwnPlaybackSnapshot
    var snapshots: @Sendable @MainActor () -> AsyncStream<OwnPlaybackSnapshot>
    var spectrum: @Sendable @MainActor () -> AsyncStream<SpectrumFrame>
}

extension OwnPlaybackClient {
    /// Does nothing and reports idle.
    static let noop = Self(
        play: { _ in },
        stop: {},
        snapshot: { .idle },
        snapshots: { AsyncStream { $0.finish() } },
        spectrum: { AsyncStream { $0.finish() } }
    )
}

extension OwnPlaybackClient: DependencyKey {
    static let liveValue = Self(
        play: { OwnPlaybackController.shared.play($0) },
        stop: { OwnPlaybackController.shared.stop() },
        snapshot: { OwnPlaybackController.shared.snapshot },
        snapshots: { OwnPlaybackController.shared.snapshots() },
        spectrum: { OwnPlaybackController.shared.spectrum() }
    )
    static let testValue = Self.noop
}

extension DependencyValues {
    var ownPlayback: OwnPlaybackClient {
        get { self[OwnPlaybackClient.self] }
        set { self[OwnPlaybackClient.self] = newValue }
    }
}
