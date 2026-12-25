import Foundation
import RemoteCore
import ScreenGuide

/// One utterance at a time over all paired devices: the first press wins.
@MainActor
final class RemoteSkywalkVoiceController {
    /// Skywalk as this controller sees it.
    struct Skywalk {
        var isLocked: @MainActor () -> Bool
        /// A press now would do nothing.
        var isRefusing: @MainActor () -> Bool = { false }
        var press: @MainActor () -> Void
        var release: @MainActor () -> Void
        var cancel: @MainActor () -> Void
        /// Up to date directly after each of the calls above.
        var progress: @MainActor () -> ScreenGuideRemoteVoice?
    }

    /// Audio that stops arriving ends the recording.
    static let patience: Duration = .seconds(3)

    private struct Utterance {
        let sessionID: UUID
        let id: UUID
        let report: RemoteSkywalkClient.Report
        var bytes = 0
        var hasEnded = false
        var reported: RemoteSkywalkVoiceState?
    }

    private let skywalk: Skywalk
    private let audio: ScreenGuideRemoteAudio
    private let clock: any Clock<Duration>
    private var current: Utterance?
    private var watchdog: Task<Void, Never>?

    init(skywalk: Skywalk, audio: ScreenGuideRemoteAudio, clock: any Clock<Duration> = ContinuousClock()) {
        self.skywalk = skywalk; self.audio = audio; self.clock = clock
    }

    func receive(_ item: RemoteSkywalkInbox.Item) {
        switch item {
        case let .sessionEnded(sessionID):
            guard let current, current.sessionID == sessionID else { return }
            // What was said completely is still answered: people put the phone away after speaking.
            if current.hasEnded { self.current = nil } else { stop(.interrupted) }
        case let .message(sessionID, message, report):
            if message.content == .begin { return begin(sessionID, message.utteranceID, report) }
            guard let current, current.sessionID == sessionID, current.id == message.utteranceID, !current.hasEnded else { return }
            switch message.content {
            case .begin: break
            case let .audio(data): append(data)
            case .end: release()
            case .cancel: stop(nil)
            }
        }
    }

    /// Call whenever Skywalk's state may have changed.
    func update() {
        guard current != nil, let progress = skywalk.progress() else { return }
        let state = RemoteSkywalkVoiceState(progress)
        if state != .listening {
            stopWatching()
            // Also when Skywalk's own limit ended the recording: chunks still on their way must not set the watchdog again.
            current?.hasEnded = true
            // Here and not in an effect, which could come so late that it ends the next utterance's audio.
            audio.finish()
        }
        report(state)
        if !progress.isActive {
            current = nil
            audio.discard()
        }
    }

    private func begin(_ sessionID: UUID, _ id: UUID, _ report: @escaping RemoteSkywalkClient.Report) {
        let refuse = { (failure: RemoteSkywalkVoiceFailure) in report(.init(utteranceID: id, state: .failed(failure))) }
        if let current {
            guard current.sessionID == sessionID else { return refuse(.busy) }
            // The same phone starts over.
            if !current.hasEnded { stop(nil) }
        }
        guard !skywalk.isLocked() else { return refuse(.locked) }
        // Asked first: earlier words, of this phone or another, may still be waiting to be read.
        guard !skywalk.isRefusing() else { return refuse(.busy) }
        audio.begin()
        current = Utterance(sessionID: sessionID, id: id, report: report)
        skywalk.press()
        watch()
        update()
    }

    private func append(_ data: Data) {
        guard RemoteSkywalkVoiceLimits.isValidChunk(data) else { return stop(.failed) }
        guard let bytes = current?.bytes, bytes + data.count <= RemoteSkywalkVoiceLimits.maximumUtteranceBytes else { return release() }
        current?.bytes = bytes + data.count
        audio.append(data)
        watch()
    }

    private func release() {
        current?.hasEnded = true
        stopWatching()
        skywalk.release()
        update()
    }

    /// `failure` is nil when the phone itself cancelled and needs no answer.
    private func stop(_ failure: RemoteSkywalkVoiceFailure?) {
        if let failure { report(.failed(failure)) }
        current = nil
        stopWatching()
        skywalk.cancel()
        audio.discard()
    }

    private func report(_ state: RemoteSkywalkVoiceState) {
        guard let current, current.reported != state else { return }
        self.current?.reported = state
        current.report(.init(utteranceID: current.id, state: state))
    }

    private func watch() {
        watchdog?.cancel()
        watchdog = Task { [weak self, clock] in
            guard (try? await clock.sleep(for: Self.patience)) != nil, !Task.isCancelled else { return }
            self?.stop(.interrupted)
        }
    }

    private func stopWatching() { watchdog?.cancel(); watchdog = nil }
}

extension RemoteSkywalkVoiceState {
    init(_ voice: ScreenGuideRemoteVoice) {
        self = switch voice {
        case .listening: .listening
        case .transcribing: .transcribing
        case .finished: .finished
        case .cancelled: .failed(.interrupted)
        case .busy: .failed(.busy)
        case .notReady: .failed(.notReady)
        case .interrupted: .failed(.locked)
        case .failed(.noSpeech): .failed(.noSpeech)
        case .failed: .failed(.failed)
        }
    }
}
