import Testing
import Foundation
@testable import AppFeature

/// Time is injected as `ContinuousClock.Instant` offsets from a fixed origin; nothing sleeps.
struct StreamReconnectPolicyTests {
    private let origin = ContinuousClock.now

    private func at(_ seconds: Int) -> ContinuousClock.Instant {
        origin.advanced(by: .seconds(seconds))
    }

    @Test func delaysBackOffThenGiveUp() {
        var policy = StreamReconnectPolicy()
        let delays = (0..<6).map { _ in policy.nextDelay() }
        #expect(delays == [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(16), nil])
    }

    @Test func attemptCountsReconnectsHandedOut() {
        var policy = StreamReconnectPolicy()
        _ = policy.nextDelay()
        _ = policy.nextDelay()
        #expect(policy.attempt == 2)
    }

    @Test func exhaustedPolicyKeepsReturningNil() {
        var policy = StreamReconnectPolicy()
        for _ in StreamReconnectPolicy.delays { _ = policy.nextDelay() }
        let next = [policy.nextDelay(), policy.nextDelay()]
        #expect(next == [nil, nil])
    }

    @Test(arguments: [(30, Duration.seconds(1)), (45, .seconds(1)), (29, .seconds(4))])
    func stablePlaybackResetsAttempts(stableSeconds: Int, expectedDelay: Duration) {
        var policy = StreamReconnectPolicy()
        _ = policy.nextDelay()
        _ = policy.nextDelay()
        policy.markStablePlayback(since: at(0), now: at(stableSeconds))
        let delay = policy.nextDelay()
        #expect(delay == expectedDelay)
    }

    @Test func stablePlaybackRevivesAnExhaustedPolicy() {
        var policy = StreamReconnectPolicy()
        for _ in StreamReconnectPolicy.delays { _ = policy.nextDelay() }
        policy.markStablePlayback(since: at(0), now: at(30))
        let delay = policy.nextDelay()
        #expect(delay == .seconds(1))
    }

    @Test func helperRestartsAreRateLimited() {
        var policy = StreamReconnectPolicy()
        let decisions = [0, 10, 20, 30, 61, 62].map { policy.allowHelperRestart(now: at($0)) }
        // The restart at 0 s has left the 60 s window by 61 s; the denied one at 30 s was never recorded.
        #expect(decisions == [true, true, true, false, true, false])
    }

    @Test func resetClearsEverything() {
        var policy = StreamReconnectPolicy()
        _ = policy.nextDelay()
        _ = policy.nextDelay()
        _ = policy.allowHelperRestart(now: at(0))
        _ = policy.allowHelperRestart(now: at(1))
        _ = policy.allowHelperRestart(now: at(2))

        policy.reset()

        #expect(policy == StreamReconnectPolicy())
        #expect(policy.attempt == 0)
        #expect(policy.helperRestarts.isEmpty)
        let delay = policy.nextDelay()
        let restartAllowed = policy.allowHelperRestart(now: at(3))
        #expect(delay == .seconds(1))
        #expect(restartAllowed)
    }
}
