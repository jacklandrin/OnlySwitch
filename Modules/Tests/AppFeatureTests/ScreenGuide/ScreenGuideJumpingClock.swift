import ComposableArchitecture

/// Never waits. Each sleep moves the time on, lets happen what was planned for it, and is written down.
final class JumpingClock: Clock {
    struct Instant: InstantProtocol {
        var offset: Duration = .zero
        func advanced(by duration: Duration) -> Self { Self(offset: offset + duration) }
        func duration(to other: Self) -> Duration { other.offset - offset }
        static func < (left: Self, right: Self) -> Bool { left.offset < right.offset }
    }

    private struct State {
        var now = Instant()
        var slept: [Duration] = []
        var events: [(at: Duration, happens: @Sendable () async -> Void)] = []
    }

    /// Far more than any wait needs. Ends one that would otherwise go on for ever.
    private let maximumSleeps: Int
    private let state = LockIsolated(State())

    init(maximumSleeps: Int = 50) { self.maximumSleeps = maximumSleeps }

    var now: Instant { state.withValue { $0.now } }
    var minimumResolution: Duration { .zero }
    var slept: [Duration] { state.withValue { $0.slept } }
    var elapsed: Duration { now.offset }

    /// What happens is awaited inside the sleep that reaches this time.
    func schedule(at time: Duration, _ happens: @escaping @Sendable () async -> Void) {
        state.withValue { $0.events.append((time, happens)) }
    }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        try Task.checkCancellation()
        let due = state.withValue { state in
            state.slept.append(state.now.duration(to: deadline))
            state.now = max(state.now, deadline)
            let due = state.events.filter { $0.at <= state.now.offset }
            state.events.removeAll { $0.at <= state.now.offset }
            return due.sorted { $0.at < $1.at }
        }
        // Outside the lock, because an event may ask for the time.
        for event in due { await event.happens() }
        try Task.checkCancellation()
        if slept.count >= maximumSleeps { throw CancellationError() }
    }
}
