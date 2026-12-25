@preconcurrency import AVFAudio
import os
import RemoteCore

private let logger = Logger(subsystem: "jacklandrin.OnlySwitchRemote", category: "Microphone")

/// One recording at a time. Buffers live in memory only.
actor RemoteMicrophoneRecorder {
    static let shared = RemoteMicrophoneRecorder()
    private typealias End = AsyncThrowingStream<Void, any Error>
    /// Ends the latest recording. Set before it starts, so that a `finish` that comes first is not lost.
    private let end = OSAllocatedUnfairLock<End.Continuation?>(initialState: nil)
    private var generation = 0

    nonisolated func record() -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { continuation in
            let (ends, end) = End.makeStream()
            self.end.withLock { $0 = end }
            let task = Task {
                do {
                    try await self.run(until: ends, end) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    if !(error is CancellationError) { logger.warning("Recording ended early") }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    nonisolated func finish() { end.withLock { $0 }?.finish() }

    private func run(until ends: End, _ end: End.Continuation, _ emit: @escaping @Sendable (Data) -> Void) async throws {
        try Task.checkCancellation()
        generation += 1
        let mine = generation
        let session = AVAudioSession.sharedInstance()
        // A newer recording has set the session up for itself.
        defer { if mine == generation { try? session.setActive(false, options: .notifyOthersOnDeactivation) } }
        // The built-in microphone: Bluetooth would take a second to switch and sound worse.
        try session.setCategory(.record, mode: .default)
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
        let tap = try RemoteMicrophoneTap(onChunk: emit) { end.finish(throwing: $0) }
        defer { tap.stop() }
        for try await _ in ends {}
        try Task.checkCancellation()
        tap.stop()
        if let rest = tap.flush() { emit(rest) }
    }
}

/// The audio engine and what happens to its buffers. Not `Sendable`: it never leaves the recorder.
/// The tap and notification closures run off the main actor and capture only `Sendable` values.
final class RemoteMicrophoneTap {
    private struct State {
        var converter: AVAudioConverter?
        var chunker = RemotePCMChunker(size: RemoteSkywalkVoiceLimits.chunkBytes)
        var isStopped = false
    }
    private let engine = AVAudioEngine()
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private var observers: [any NSObjectProtocol] = []

    init(onChunk: @escaping @Sendable (Data) -> Void, onFailure: @escaping @Sendable (RemoteMicrophoneError) -> Void) throws {
        let input = engine.inputNode
        // Read after the session is active. A stale format raises an exception that Swift cannot catch.
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RemoteMicrophoneError.unavailable }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if type == AVAudioSession.InterruptionType.began.rawValue { onFailure(.interrupted) }
            },
            // Another input was plugged in or removed.
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in onFailure(.interrupted) },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { _ in
                onFailure(.interrupted)
            },
        ]
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: format) { [state] buffer, _ in
            let chunks = state.withLockUnchecked { state -> [Data]? in
                guard !state.isStopped else { return [] }
                return Self.pcm(buffer, using: &state.converter).map { state.chunker.append($0) }
            }
            guard let chunks else { return onFailure(.unavailable) }
            chunks.forEach(onChunk)
        }
        engine.prepare()
        do { try engine.start() } catch {
            stop()
            throw RemoteMicrophoneError.unavailable
        }
    }

    func stop() {
        let wasRunning = state.withLockUnchecked { state in
            defer { state.isStopped = true }
            return !state.isStopped
        }
        guard wasRunning else { return }
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    func flush() -> Data? { state.withLockUnchecked { $0.chunker.flush() } }

    /// 16 kHz mono Int16 bytes, or nil when the buffer cannot be converted.
    static func pcm(_ buffer: AVAudioPCMBuffer, using converter: inout AVAudioConverter?) -> Data? {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: Double(RemoteSkywalkVoiceLimits.sampleRate), channels: 1, interleaved: true
        ) else { return nil }
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
        guard let converter, let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        // Safe: the converter calls the block only during `convert`, on this thread.
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        let status = converter.convert(to: result, error: nil) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        guard status != .error, let samples = result.int16ChannelData?[0] else { return nil }
        return Data(bytes: samples, count: Int(result.frameLength) * 2)
    }
}
