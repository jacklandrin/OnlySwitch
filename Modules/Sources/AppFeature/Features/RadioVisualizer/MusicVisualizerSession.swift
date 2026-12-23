import AudioVisualizer
import CoreAudio
import Foundation

struct MusicVisualizerInput: Equatable {
    let source: MusicSpectrumSource
    let processes: [UInt32]

    static func isPlaying(state: MusicPlaybackState, hasOutput: Bool) -> Bool {
        // On launch there may be no distributed playback notification yet.
        state.isActiveState || (state == .stopped && hasOutput)
    }

    @MainActor static func current() -> Self? {
        let apple = NowPlayingMusicLive.appleMusicBundleID
        let spotify = NowPlayingMusicLive.spotifyBundleID
        let musicRunning = NowPlayingMusicLive.runningProcessIdentifier(bundleID: apple) != nil
        let spotifyRunning = NowPlayingMusicLive.runningProcessIdentifier(bundleID: spotify) != nil
        guard musicRunning || spotifyRunning else { return nil }

        var outputs: [String: [UInt32]] = [:]
        if #available(macOS 14.4, *) {
            for object in SystemAudioMixer.processObjectIDs() {
                guard SystemAudioMixer.boolProperty(kAudioProcessPropertyIsRunningOutput, of: object),
                      let pid = SystemAudioMixer.pidProperty(of: object),
                      let bundle = SystemAudioMixer.owningApplication(of: pid)?.bundleIdentifier,
                      bundle == apple || bundle == spotify else { continue }
                outputs[bundle, default: []].append(object)
            }
        }
        let musicIDs = outputs[apple, default: []].sorted()
        let spotifyIDs = outputs[spotify, default: []].sorted()
        guard let source = MusicSpectrumSource.select(
            appleMusic: musicRunning && isPlaying(state: AppleMusicSwitch.shared.state, hasOutput: !musicIDs.isEmpty),
            spotify: spotifyRunning && isPlaying(state: SpotifySwitch.shared.state, hasOutput: !spotifyIDs.isEmpty)
        ) else { return nil }
        return Self(source: source, processes: source == .appleMusic ? musicIDs : spotifyIDs)
    }
}

@MainActor
final class MusicVisualizerSession {
    typealias Stop = @MainActor () -> Void
    typealias Capture = @MainActor ([UInt32], @escaping @MainActor @Sendable (SpectrumFrame) -> Void) -> Stop
    private let capture: Capture
    private var stop: Stop?
    private var input: MusicVisualizerInput?
    private var generation = 0
    private var pending: SpectrumFrame?
    private var spectrum = MusicSpectrum()

    init(capture: @escaping Capture) {
        self.capture = capture
    }

    func update(_ next: MusicVisualizerInput?) {
        guard input != next else { return }
        generation &+= 1
        stop?()
        stop = nil
        pending = nil
        input = next
        spectrum = MusicSpectrum()
        guard let next, !next.processes.isEmpty else { return }
        stop = capture(next.processes) { [weak self, generation] frame in
            guard let self, self.generation == generation else { return }
            self.pending = frame
        }
    }

    func frame(at time: Double) -> SpectrumFrame? {
        guard input != nil else { return nil }
        defer { pending = nil }
        return spectrum.next(pending, at: time)
    }
}
