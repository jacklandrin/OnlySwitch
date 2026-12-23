import AudioVisualizer
import AVFoundation
import CPlaybackTap
import CoreAudio
import Dispatch
import Foundation
import MediaToolbox

enum SpectrumTapPlan: Equatable {
    case install, mixedOutput, unavailable
}

extension SpectrumTapPlan {
    /// macOS 27 can tap mixed item output, including live/HLS assets without public audio tracks.
    static func decide(audioTrackCount: Int, timedOut: Bool, supportsMixedOutput: Bool = false) -> SpectrumTapPlan {
        if supportsMixedOutput { return .mixedOutput }
        return audioTrackCount > 0 && !timedOut ? .install : .unavailable
    }
}

/// Shared by the playback helper and external music taps. All mutable state is confined to `queue`; the C tap writes the ring on the
/// render thread and never touches Swift state.
final class PlaybackSpectrumTap: @unchecked Sendable { // confined to `queue`, checked with dispatchPrecondition
    private static let framesPerSecond = 24
    private static let ringCapacity = 16_384

    private let queue = DispatchQueue(label: "com.onlyswitch.playback-tap.analysis", qos: .userInitiated)
    private let onFrame: @Sendable (SpectrumFrame) -> Void
    private var ring: OpaquePointer?
    private var timer: DispatchSourceTimer?
    private var analyzer: SpectrumAnalyzer
    private var window: [Float]
    private var scratch: [Float]
    private var levels: [Float]
    private var formatGeneration: UInt32 = 0
    private var sequence: UInt32 = 0
    private var invalidated = false

    init(onFrame: @escaping @Sendable (SpectrumFrame) -> Void) {
        self.onFrame = onFrame
        ring = OSPTRingCreate(Self.ringCapacity)
        analyzer = SpectrumAnalyzer(sampleRate: 44_100)
        window = [Float](repeating: 0, count: analyzer.fftSize)
        scratch = [Float](repeating: 0, count: Self.ringCapacity)
        levels = [Float](repeating: 0, count: analyzer.layout.binRanges.count)
    }

    deinit {
        timer?.cancel()
        if let ring { OSPTRingRelease(ring) }
    }

    /// The IO block owns a separate reference, including while a final callback is in flight.
    /// Only the single producer writes samples. The ring synchronizes with the drain via C atomics.
    private final class ProcessWriter: @unchecked Sendable {
        let ring: OpaquePointer

        init(_ ring: OpaquePointer) {
            self.ring = ring
            OSPTRingRetain(ring)
        }

        deinit { OSPTRingRelease(ring) }
    }

    func makeProcessWriter(sampleRate: Double) -> AudioDeviceIOBlock? {
        queue.sync {
            guard !invalidated, let ring else { return nil }
            OSPTRingSetSampleRate(ring, sampleRate)
            let writer = ProcessWriter(ring)
            return { _, input, _, _, _ in
                OSPTRingWriteStereo(writer.ring, input)
            }
        }
    }

    /// Returns nil (analysis unavailable) when the tap cannot be created.
    func makeAudioMix(for track: AVAssetTrack) -> AVAudioMix? {
        makeAudioMix(track: track, mixedOutput: false)
    }

    /// Uses the macOS 27 mixed-output API: no AVAssetTrack is needed for live streams.
    func makeMixedAudioMix() -> AVAudioMix? {
        makeAudioMix(track: nil, mixedOutput: true)
    }

    private func makeAudioMix(track: AVAssetTrack?, mixedOutput: Bool) -> AVAudioMix? {
        queue.sync {
            guard !invalidated, let ring else { return nil }
            var tapRef: Unmanaged<MTAudioProcessingTap>?
            let status: OSStatus
            let parameters: AVMutableAudioMixInputParameters
            if mixedOutput {
                guard #available(macOS 27, *) else { return nil }
                status = OSPTCreateMixedTap(ring, &tapRef)
                // The no-track initializer targets AVAudioMixInputParametersTrackMixID.
                parameters = AVMutableAudioMixInputParameters()
            } else {
                status = OSPTCreateTap(ring, &tapRef)
                parameters = AVMutableAudioMixInputParameters(track: track)
            }
            guard status == noErr, let tap = tapRef?.takeRetainedValue() else { return nil }
            parameters.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            return mix
        }
    }

    /// Flips the C flag and starts or stops the 24 Hz drain timer.
    func setEnabled(_ enabled: Bool) {
        queue.async { [self] in
            dispatchPrecondition(condition: .onQueue(queue))
            guard !invalidated, let ring else { return }
            if enabled {
                guard timer == nil else { return }
                let capacity = scratch.count
                while OSPTRingRead(ring, &scratch, capacity) > 0 {} // drop stale samples
                OSPTRingSetEnabled(ring, true)
                let source = DispatchSource.makeTimerSource(queue: queue)
                source.schedule(deadline: .now(), repeating: .nanoseconds(1_000_000_000 / Self.framesPerSecond),
                                leeway: .milliseconds(10))
                source.setEventHandler { [weak self] in self?.tick() }
                timer = source
                source.resume()
            } else {
                OSPTRingSetEnabled(ring, false)
                timer?.cancel()
                timer = nil
            }
        }
    }

    /// Stops the timer, disables the tap and releases this object's ring reference.
    func invalidate() {
        queue.async { [self] in
            dispatchPrecondition(condition: .onQueue(queue))
            invalidated = true
            timer?.cancel()
            timer = nil
            if let ring {
                OSPTRingSetEnabled(ring, false)
                OSPTRingRelease(ring) // the live tap holds its own reference until finalize
            }
            ring = nil
        }
    }

    private func tick() {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !invalidated, let ring else { return }
        let generation = OSPTRingFormatGeneration(ring)
        if generation != formatGeneration {
            formatGeneration = generation
            let rate = OSPTRingSampleRate(ring)
            if rate > 0 { analyzer.updateSampleRate(rate) }
            analyzer.reset()
        }
        let rate = OSPTRingSampleRate(ring)
        guard rate > 0 else { return }
        let hop = min(max(Int(rate) / Self.framesPerSecond, 1), scratch.count)
        guard OSPTRingAvailable(ring) >= hop else { return }
        let capacity = scratch.count
        let count = OSPTRingRead(ring, &scratch, capacity)
        guard count > 0 else { return }
        shiftWindow(by: count)
        let rms = window.withUnsafeBufferPointer { samples in
            levels.withUnsafeMutableBufferPointer { analyzer.analyze(window: samples, into: $0) }
        }
        sequence &+= 1
        onFrame(SpectrumFrame(sequence: sequence, levels: levels, rms: rms))
    }

    private func shiftWindow(by count: Int) {
        let size = window.count
        window.withUnsafeMutableBufferPointer { destination in
            scratch.withUnsafeBufferPointer { source in
                guard let target = destination.baseAddress, let input = source.baseAddress else { return }
                if count >= size {
                    target.update(from: input + (count - size), count: size)
                } else {
                    target.update(from: target + count, count: size - count) // overlapping move is allowed
                    (target + (size - count)).update(from: input, count: count)
                }
            }
        }
    }
}
