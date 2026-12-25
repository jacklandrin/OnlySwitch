import AVFoundation
import OSLog
import ScreenGuide
import Speech

/// One recording at a time: the Mac's or the phone's microphone to recognizer to text. Never logs what was said.
@available(macOS 26.0, *)
actor ScreenGuideVoiceSession {
    static let shared = ScreenGuideVoiceSession()
    /// People release the key while finishing the last word.
    private static let tail: Duration = .milliseconds(250)
    private var release: AsyncStream<Void>.Continuation?

    func finish() { release?.yield() }

    nonisolated func listen(
        _ locale: ScreenGuideSpeechLocale, _ source: ScreenGuideVoiceSource
    ) -> AsyncThrowingStream<ScreenGuideVoiceEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.record(locale, source) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    if !(error is CancellationError) {
                        Logger.screenGuide.warning("Recording failed: \(String(describing: error as? ScreenGuideVoiceFailure), privacy: .public)")
                    }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func record(
        _ locale: ScreenGuideSpeechLocale, _ source: ScreenGuideVoiceSource, emit: @escaping @Sendable (ScreenGuideVoiceEvent) -> Void
    ) async throws {
        let transcriber = ScreenGuideSpeechModels.Module(locale)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber.module])
        else { throw ScreenGuideVoiceFailure.recordingFailed }
        let analyzer = SpeechAnalyzer(
            modules: [transcriber.module], options: .init(priority: .userInitiated, modelRetention: .lingering)
        )
        try await analyzer.prepareToAnalyze(in: format)
        let (inputs, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        // Ends on release or at the end of the phone's audio, or with the microphone's failure.
        let (releases, released) = AsyncThrowingStream.makeStream(of: Void.self)
        let (keyUps, keyUp) = AsyncStream.makeStream(of: Void.self)
        // Preparing suspends; a recording cancelled meanwhile must not take the key-up from its successor.
        try Task.checkCancellation()
        release = keyUp
        let first = OSAllocatedUnfairLock(initialState: true)
        let onBuffer: @Sendable (AVAudioPCMBuffer) -> Void = { buffer in
            if first.withLock({ isFirst in defer { isFirst = false }; return isFirst }) { emit(.started) }
            input.yield(AnalyzerInput(buffer: buffer))
        }
        let microphone: any ScreenGuideAudioSource
        do {
            switch source {
            case .mac:
                microphone = try ScreenGuideMicrophone(format: format, onBuffer: onBuffer) { released.finish(throwing: $0) }
            case .remote:
                let audio = ScreenGuideRemoteAudio.shared.stream()
                // Asked after taking it: a recording cancelled just now may have got its successor's audio, and
                // reading that in a cancelled task would end it.
                try Task.checkCancellation()
                microphone = ScreenGuideRemoteMicrophone(
                    format: format, audio: audio, onBuffer: onBuffer,
                    onFailure: { released.finish(throwing: $0) }, onEnd: { released.finish() }
                )
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
        // Started only now: dropping `keyUp` does not end the loop, so every path below cancels it.
        let relay = Task { for await _ in keyUps { released.finish() } }
        let reader = Task { try await transcriber.transcript { emit(.partial($0)) } }
        do {
            try Task.checkCancellation()
            try await analyzer.start(inputSequence: inputs)
            microphone.start()
            for try await _ in releases {}
            try Task.checkCancellation()
            // The phone keeps its own tail.
            if source == .mac { try await Task.sleep(for: Self.tail) }
            await microphone.stop()
            input.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            let text = try await reader.value
            relay.cancel()
            emit(.finished(text))
        } catch {
            await microphone.stop()
            input.finish()
            relay.cancel()
            reader.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}
