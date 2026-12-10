import Foundation
import Switches

/// The `AudioPlayer` that background noise uses. It forwards to `OwnPlaybackController`, which keeps radio
/// and noise mutually exclusive on the shared helper.
@MainActor
final class NoisePlaybackAdapter: @preconcurrency AudioPlayer {
    /// Created on first use, which is always on the main thread (like the player it replaces).
    nonisolated static let shared = MainActor.assumeIsolated {
        NoisePlaybackAdapter(controller: .shared)
    }

    private let controller: OwnPlaybackController
    private weak var noiseItem: CommonPlayerItem?
    private var observation: Task<Void, Never>?
    var bufferring = false

    /// While radio is the active owner this is a stand-in for it, so callers that ask "is another source
    /// playing?" still get the answer they had when radio was a `CommonPlayerItem`.
    var currentPlayerItem: CommonPlayerItem? {
        get {
            let current = controller.snapshot
            if current.isActive, case .radio = current.owner { return OtherSourceItem(controller: controller) }
            return noiseItem
        }
        set { noiseItem = newValue }
    }

    init(controller: OwnPlaybackController) {
        self.controller = controller
        controller.onOwnerReplaced = { [weak self, weak controller] owner in
            guard case .noise = owner else { return }
            // A noise track change replaces one noise owner with another for the same item: it keeps playing.
            // Stopping here would also re-enter the controller mid-effect and orphan the new helper playback.
            if case .noise = controller?.snapshot.owner { return }
            self?.noiseStopped()
        }
        observation = Task { [weak self, controller] in
            for await snapshot in controller.snapshots() {
                guard let self else { return }
                bufferring = snapshot.phase == .connecting || snapshot.phase == .buffering
                if case .noise = snapshot.owner, snapshot.phase == .failed { noiseStopped() }
            }
        }
    }

    deinit { observation?.cancel() }

    func play(stream item: CommonPlayerItem) {
        guard let url = item.url else {
            item.isPlaying = false
            return
        }
        noiseItem = item
        controller.play(.init(owner: .noise(trackID: item.title), url: url, title: item.title))
        if case .noise = controller.snapshot.owner, controller.snapshot.isActive { return }
        item.isPlaying = false
    }

    func stop() {
        guard case .noise = controller.snapshot.owner else { return }
        controller.stop()
    }

    func pause() { stop() }

    /// Media keys while noise is the last owner.
    func handleRemote(_ command: OwnPlaybackRemoteCommand) {
        guard let item = noiseItem else { return }
        switch command {
        case .play: item.isPlaying = true
        case .pause: item.isPlaying = false
        case .toggle: item.isPlaying.toggle()
        case .next: item.nextTrack()
        case .previous: item.previousTrack()
        }
        NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: SwitchType.backNoises)
    }

    private func noiseStopped() {
        guard let item = noiseItem, item.isPlaying else { return }
        item.isPlaying = false
        NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: SwitchType.backNoises)
    }
}

/// Stands in for whichever non-noise source currently owns playback.
@MainActor
private final class OtherSourceItem: @preconcurrency CommonPlayerItem {
    private let controller: OwnPlaybackController
    init(controller: OwnPlaybackController) { self.controller = controller }

    var isPlaying: Bool {
        get { controller.snapshot.isActive }
        set { if !newValue { controller.stop() } }
    }
    var title: String {
        get { controller.snapshot.title }
        set {}
    }
    var trackInfo: String {
        get { controller.snapshot.trackInfo }
        set {}
    }
    var url: URL? {
        get { nil }
        set {}
    }
    var type: PlayerType { .Radio }
    func nextTrack() {}
    func previousTrack() {}
}
