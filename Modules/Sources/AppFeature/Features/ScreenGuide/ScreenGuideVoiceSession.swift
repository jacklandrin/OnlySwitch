import AVFoundation
import OSLog
import ScreenGuide
import Speech

/// One recording at a time: microphone to recognizer to text. Never logs what was said.
@available(macOS 26.0, *)
actor ScreenGuideVoiceSession {
    static let shared = ScreenGuideVoiceSession()
    /// People release the key while finishing the last word.
    private static let tail: Duration = .milliseconds(250)
    private var release: AsyncStream<Void>.Continuation?

    func finish() { release?.yield() }

    nonisolated func listen(_ locale: ScreenGuideSpeechLocale) -> AsyncThrowingStream<ScreenGuideVoiceEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.record(locale) { continuation.yield($0) }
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
        _ locale: ScreenGuideSpeechLocale, emit: @escaping @Sendable (ScreenGuideVoiceEvent) -> Void
    ) async throws {
        let transcriber = ScreenGuideSpeechModels.Module(locale)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber.module])
        else { throw ScreenGuideVoiceFailure.recordingFailed }
        let analyzer = SpeechAnalyzer(
            modules: [transcriber.module], options: .init(priority: .userInitiated, modelRetention: .lingering)
        )
        try await analyzer.prepareToAnalyze(in: format)
        let (inputs, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        // Ends on release, or with the microphone's failure.
        let (releases, released) = AsyncThrowingStream.makeStream(of: Void.self)
        let (keyUps, keyUp) = AsyncStream.makeStream(of: Void.self)
        // Preparing suspends; a recording cancelled meanwhile must not take the key-up from its successor.
        try Task.checkCancellation()
        release = keyUp
        let first = OSAllocatedUnfairLock(initialState: true)
        let microphone: ScreenGuideMicrophone
        do {
            microphone = try ScreenGuideMicrophone(format: format) { buffer in
                if first.withLock({ isFirst in defer { isFirst = false }; return isFirst }) { emit(.started) }
                input.yield(AnalyzerInput(buffer: buffer))
            } onFailure: { released.finish(throwing: $0) }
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
            try await Task.sleep(for: Self.tail)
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
