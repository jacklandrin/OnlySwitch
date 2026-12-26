import Foundation

/// Whether Skywalk's voice can be heard. The room answers for a moment after the last word, hence the tail.
@MainActor
final class ScreenGuideSpeechActivity {
    private(set) var isActive = false
    private let tail: Duration
    private var ending: Task<Void, Never>?
    private var listeners: [UUID: AsyncStream<Bool>.Continuation] = [:]

    init(tail: Duration = .milliseconds(400)) { self.tail = tail }

    func set(_ isSpeaking: Bool) {
        ending?.cancel()
        ending = nil
        if isSpeaking { return update(true) }
        ending = Task { [weak self, tail] in
            guard (try? await Task.sleep(for: tail)) != nil else { return }
            self?.update(false)
        }
    }

    /// What is true now, then every change.
    func stream() -> AsyncStream<Bool> {
        let (stream, continuation) = AsyncStream.makeStream(of: Bool.self)
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in Task { @MainActor in self?.listeners[id] = nil } }
        continuation.yield(isActive)
        return stream
    }

    private func update(_ isActive: Bool) {
        guard self.isActive != isActive else { return }
        self.isActive = isActive
        for listener in listeners.values { listener.yield(isActive) }
    }
}
