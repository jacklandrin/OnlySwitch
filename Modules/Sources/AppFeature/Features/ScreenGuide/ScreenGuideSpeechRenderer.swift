@preconcurrency import AVFoundation
import os
import ScreenGuide

/// What Skywalk is saying, for the recognizer to compare with. In memory only.
final class ScreenGuideSpokenWords: Sendable {
    static let shared = ScreenGuideSpokenWords()
    /// The room and the recognizer lag behind.
    private static let memory: Duration = .seconds(2)
    private let state = OSAllocatedUnfairLock<(text: String, ended: ContinuousClock.Instant?)>(initialState: ("", .now - .seconds(60)))

    func begin(_ text: String) {
        state.withLock { state in
            // A sentence that has just ended may still be on its way.
            let isRecent = state.ended.map { $0 + Self.memory > .now } ?? true
            state = (isRecent ? state.text.suffix(400) + " " + text : text, nil)
        }
    }

    func end() { state.withLock { $0.ended = $0.ended ?? .now } }

    var recent: String? { hasEnded(before: Self.memory) ? nil : state.withLock(\.text) }
    /// Or stopped so recently that the recognizer is still behind.
    var isSpeaking: Bool { !hasEnded(before: .milliseconds(600)) }

    private func hasEnded(before time: Duration) -> Bool {
        state.withLock { state in state.ended.map { $0 + time <= .now } ?? false }
    }
}

/// Turns a text into sound without playing it.
@MainActor
final class ScreenGuideSpeechRenderer: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private let chunks: AsyncStream<[Float]>.Continuation
    private var me: ScreenGuideSpeechRenderer?
    /// The system has stopped working on it without a word.
    private static let patience: Duration = .seconds(5)
    private let latest = OSAllocatedUnfairLock(initialState: ContinuousClock.now)

    /// In mono, at the rate of `ScreenGuideDuplexUnit`. The system makes them faster than they are played.
    static func render(_ utterance: AVSpeechUtterance) -> AsyncStream<[Float]> {
        let (stream, chunks) = AsyncStream.makeStream(of: [Float].self)
        ScreenGuideSpeechRenderer(chunks).start(utterance)
        return stream
    }

    private init(_ chunks: AsyncStream<[Float]>.Continuation) {
        self.chunks = chunks
        super.init()
        synthesizer.delegate = self
    }

    private func start(_ utterance: AVSpeechUtterance) {
        // Until the system has finished, which it also does when nobody listens any more.
        me = self
        synthesizer.write(utterance, toBufferCallback: Self.converting(chunks, latest))
        Task { [weak self] in
            while let self, me != nil {
                if latest.withLock({ $0 }) + Self.patience < .now { return finish() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private nonisolated static func converting(
        _ chunks: AsyncStream<[Float]>.Continuation, _ latest: OSAllocatedUnfairLock<ContinuousClock.Instant>
    ) -> AVSpeechSynthesizer.BufferCallback {
        // The system calls it for one buffer after another.
        nonisolated(unsafe) var converter: AVAudioConverter?
        let format = AVAudioFormat(standardFormatWithSampleRate: ScreenGuideDuplexUnit.sampleRate, channels: 1)
        return { buffer in
            latest.withLock { $0 = .now }
            guard let format, let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0,
                  let result = ScreenGuideMicrophone.convert(buffer, to: format, using: &converter),
                  let samples = result.floatChannelData?[0], result.frameLength > 0 else { return }
            chunks.yield(Array(UnsafeBufferPointer(start: samples, count: Int(result.frameLength))))
        }
    }

    private func finish() {
        chunks.finish()
        me = nil
    }

    // The buffers do not tell that they were the last ones.
    nonisolated func speechSynthesizer(_: AVSpeechSynthesizer, didFinish _: AVSpeechUtterance) { Task { @MainActor in finish() } }
    nonisolated func speechSynthesizer(_: AVSpeechSynthesizer, didCancel _: AVSpeechUtterance) { Task { @MainActor in finish() } }
}
