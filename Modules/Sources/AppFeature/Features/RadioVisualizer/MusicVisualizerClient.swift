import AudioVisualizer
import Dependencies
import Foundation

struct MusicVisualizerClient: DependencyKey, Sendable {
    struct Update: Sendable {
        let input: MusicVisualizerInput?
        let frame: SpectrumFrame?
    }

    var updates: @MainActor @Sendable () -> AsyncStream<Update>
    static let liveValue = Self { MusicVisualizerHub.shared.updates() }
    static let testValue = Self { AsyncStream { $0.finish() } }
}

extension DependencyValues {
    var musicVisualizer: MusicVisualizerClient {
        get { self[MusicVisualizerClient.self] }
        set { self[MusicVisualizerClient.self] = newValue }
    }
}

/// All visible hosts share one tap. A visibility check alone never starts a capture.
@MainActor
final class MusicVisualizerHub {
    typealias Update = MusicVisualizerClient.Update
    static let shared = MusicVisualizerHub()
    private var subscribers: [UUID: AsyncStream<Update>.Continuation] = [:]
    private var monitor: Task<Void, Never>?
    private var currentInput: MusicVisualizerInput?

    // Auto-hide can change much faster than playback. Avoid scanning Core Audio on each AX poll.
    private var nextIdleCheck = ContinuousClock.now
    private var idlePlayback = false

    var isPlaying: Bool {
        if monitor != nil { return currentInput != nil }
        if ContinuousClock.now >= nextIdleCheck {
            idlePlayback = MusicVisualizerInput.current() != nil
            nextIdleCheck = .now + .milliseconds(750)
        }
        return idlePlayback
    }
    private let session = MusicVisualizerSession { processes, receive in
        guard #available(macOS 14.4, *) else { return {} }
        let (lifetime, end) = AsyncStream<Void>.makeStream()
        // Device creation can wait for system consent. Keep setup and teardown off the UI actor.
        let worker = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled, let tap = MusicProcessTap(processes: processes, onFrame: { frame in
                Task { @MainActor in receive(frame) }
            }) else { return }
            defer { withExtendedLifetime(tap) {} }
            for await _ in lifetime {}
        }
        return {
            worker.cancel()
            end.finish()
        }
    }

    func updates() -> AsyncStream<Update> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Update>.makeStream(bufferingPolicy: .bufferingNewest(1))
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.remove(id) }
        }
        if monitor == nil {
            monitor = Task { await run() }
        }
        return stream
    }

    private func remove(_ id: UUID) {
        subscribers[id] = nil
        guard subscribers.isEmpty else { return }
        monitor?.cancel()
        monitor = nil
        currentInput = nil
        nextIdleCheck = .now
        session.update(nil)
    }

    private func run() async {
        var nextCheck = 0.0
        while !Task.isCancelled {
            let time = ProcessInfo.processInfo.systemUptime
            if time >= nextCheck {
                let current = MusicVisualizerInput.current()
                if current != currentInput {
                    currentInput = current
                    session.update(current)
                    if current == nil { publish(Update(input: nil, frame: nil)) }
                }
                nextCheck = time + 0.5
            }
            if let frame = session.frame(at: time) {
                publish(Update(input: currentInput, frame: frame))
            }
            try? await Task.sleep(for: currentInput == nil ? .milliseconds(500) : .milliseconds(42))
        }
    }

    private func publish(_ update: Update) {
        for subscriber in subscribers.values { subscriber.yield(update) }
    }
}
