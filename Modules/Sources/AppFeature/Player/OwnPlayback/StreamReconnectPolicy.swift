import Foundation

struct StreamReconnectPolicy: Sendable, Equatable {
    static let delays: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(16)]
    static let stableAfter: Duration = .seconds(30)
    static let helperRestartLimit = 3            // per 60 s window
    static let helperRestartWindow: Duration = .seconds(60)
    private(set) var attempt = 0
    private(set) var helperRestarts: [ContinuousClock.Instant] = []

    /// Returns nil when retries are exhausted (the state becomes .failed).
    mutating func nextDelay() -> Duration? {
        guard attempt < Self.delays.count else { return nil }
        defer { attempt += 1 }
        return Self.delays[attempt]
    }

    /// Resets `attempt` once playback has been stable for `stableAfter`.
    mutating func markStablePlayback(since start: ContinuousClock.Instant, now: ContinuousClock.Instant) {
        if now - start >= Self.stableAfter { attempt = 0 }
    }

    /// Allows at most `helperRestartLimit` restarts within a 60 s window; a denied request is not recorded.
    mutating func allowHelperRestart(now: ContinuousClock.Instant) -> Bool {
        helperRestarts.removeAll { now - $0 >= Self.helperRestartWindow }
        guard helperRestarts.count < Self.helperRestartLimit else { return false }
        helperRestarts.append(now)
        return true
    }

    mutating func reset() {
        attempt = 0
        helperRestarts = []
    }
}
