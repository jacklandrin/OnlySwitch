@preconcurrency import AVFoundation
import os
import RemoteCore
import ScreenGuide

/// Where a recording comes from.
protocol ScreenGuideAudioSource: Sendable {
    func start()
    /// Returns after the last buffer has been delivered.
    func stop() async
    /// The same for a recording that nobody wants any more.
    func discard() async
}

extension ScreenGuideAudioSource {
    func discard() async { await stop() }
}

extension ScreenGuideMicrophone: ScreenGuideAudioSource {}

/// The phone's audio in the recognizer's format.
final class ScreenGuideRemoteMicrophone: ScreenGuideAudioSource, Sendable {
    private let run: @Sendable () async -> Void
    private let task = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    init(
        format: AVAudioFormat, audio: AsyncStream<Data>, onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
        onFailure: @escaping @Sendable (ScreenGuideVoiceFailure) -> Void, onEnd: @escaping @Sendable () -> Void
    ) {
        run = {
            var converter: AVAudioConverter?
            for await data in audio {
                guard let recorded = Self.buffer(data),
                      let buffer = ScreenGuideMicrophone.convert(recorded, to: format, using: &converter)
                else { return onFailure(.recordingFailed) }
                if buffer.frameLength > 0 { onBuffer(buffer) }
            }
            onEnd()
        }
    }

    func start() { task.withLock { $0 = Task { [run] in await run() } } }

    func stop() async {
        let task = task.withLock { $0 }
        task?.cancel()
        await task?.value
    }

    static func buffer(_ data: Data) -> AVAudioPCMBuffer? {
        guard RemoteSkywalkVoiceLimits.isValidChunk(data),
              let format = AVAudioFormat(
                  commonFormat: .pcmFormatInt16, sampleRate: Double(RemoteSkywalkVoiceLimits.sampleRate), channels: 1, interleaved: true
              ),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(data.count / 2)),
              let samples = buffer.int16ChannelData?[0]
        else { return nil }
        buffer.frameLength = buffer.frameCapacity
        data.withUnsafeBytes { UnsafeMutableRawBufferPointer(start: samples, count: data.count).copyMemory(from: $0) }
        return buffer
    }
}
