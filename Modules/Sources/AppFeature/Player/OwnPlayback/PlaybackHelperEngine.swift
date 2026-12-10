import AVFoundation
import Extensions
import Foundation
import os

/// Only the helper constructs audible AVFoundation players. The host retains UI, Now Playing,
/// track navigation and user preferences, while metadata and spectrum frames return over stdout.
/// stdout is the protocol pipe: log only through `Logger`, never `print`.
@MainActor
final class PlaybackHelperEngine: NSObject, @preconcurrency AVPlayerItemMetadataOutputPushDelegate {
    /// One `AVPlayer` serves every stream; each stream gets a fresh `AVPlayerItem`.
    let player = AVPlayer()
    var noise: AVAudioPlayer?
    var spectrumTap: PlaybackSpectrumTap?
    var streamTask: Task<Void, Never>?
    var streamObservations: [NSKeyValueObservation] = []
    var streamNotifications: [NSObjectProtocol] = []
    /// Incremented by every play/stop so work that resumes after an `await` can detect supersession.
    var streamGeneration = 0
    var lastTrackInfo: String?
    var desiredPlaybackActive = false
    var analysisDemand = false
    var playbackID: UUID?
    var volume: Float = 1
    private let output: FileHandle
    private let encoder = PlaybackHelperJSON.makeEncoder()

    init(output: FileHandle) { self.output = output; super.init() }

    func announceReady() {
        emit(.init(protocolVersion: PlaybackHelperEvent.currentProtocolVersion, isReady: true))
    }

    func perform(_ command: PlaybackHelperCommand) {
        switch command.action {
        case .play:
            guard let raw = command.url, raw.utf8.count <= 8_192,
                  let url = URL(string: raw), ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") else { return }
            stop(emitStatus: false)
            playbackID = command.playbackID
            desiredPlaybackActive = true
            setVolume(command.volume ?? volume)
            if command.isNoise == true { startNoise(url: url) } else { startStream(url: url) }
        case .pause:
            desiredPlaybackActive = false
            player.pause(); noise?.pause()
            emit(.init(isBuffering: false))
        case .stop:
            stop()
        case .volume:
            setVolume(command.volume ?? volume)
        case .visible:
            analysisDemand = command.isVisible == true
            spectrumTap?.setEnabled(analysisDemand)
        case .shutdown:
            shutdown()
        }
    }

    func shutdown() -> Never { stop(emitStatus: false); exit(EXIT_SUCCESS) }

    func emit(_ event: PlaybackHelperEvent) {
        var event = event
        event.playbackID = playbackID
        guard var data = try? encoder.encode(event), data.count <= PlaybackHelperLineFramer.maximumFrameSize else { return }
        data.append(10)
        do { try output.write(contentsOf: data) } catch { shutdown() }
    }

    private func setVolume(_ value: Float) {
        volume = value.isFinite ? min(1, max(0, value)) : 0
        player.volume = volume
        noise?.volume = volume
    }

    private func startNoise(url: URL) {
        guard let sound = try? AVAudioPlayer(contentsOf: url) else {
            Logger.audio.error("helper could not open noise file")
            emit(.init(phase: .failed, isBuffering: false, hasFailed: true)); return
        }
        noise = sound
        sound.numberOfLoops = -1
        sound.volume = volume
        let started = sound.play()
        emit(.init(phase: started ? .playing : .failed, isBuffering: false, hasFailed: !started))
    }

    func stop(emitStatus: Bool = true) {
        desiredPlaybackActive = false
        streamGeneration += 1
        streamTask?.cancel()
        streamTask = nil
        teardownStream()
        noise?.stop()
        noise = nil
        if emitStatus { emit(.init(isBuffering: false)) }
    }
}
