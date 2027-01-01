import Foundation

/// Keeps the last reading from a music player, because every read blocks the main actor until the player answers.
///
/// Players post a notification when playback changes, which makes the next read fresh. The lifetime only limits
/// how long a change without a notification stays unseen.
@MainActor
final class PlayerReadingCache<Value> {
    struct Key: Equatable {
        /// A relaunched player has a new process identifier.
        let processIdentifier: pid_t
        let notificationCount: Int
    }

    private let lifetime: TimeInterval
    private let settlingTime: TimeInterval
    private let uptime: () -> TimeInterval
    private var key: Key?
    private var changedAt: TimeInterval = 0
    private var reading: (value: Value, expiresAt: TimeInterval)?

    /// - Parameter settlingTime: A player can briefly report old or empty values after a change, so readings
    ///   are not kept during this time.
    init(
        lifetime: TimeInterval = 10,
        settlingTime: TimeInterval = 2,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.lifetime = lifetime
        self.settlingTime = settlingTime
        self.uptime = uptime
    }

    /// - Parameter isReliable: `false` for a failed or empty reading, which is not kept, so the next read can
    ///   recover from it.
    func value(for key: Key, isReliable: (Value) -> Bool, read: () -> Value) -> Value {
        let now = uptime()
        if key != self.key {
            self.key = key
            changedAt = now
            reading = nil
        }
        if let reading, reading.expiresAt > now { return reading.value }

        let value = read()
        reading = now - changedAt >= settlingTime && isReliable(value) ? (value, now + lifetime) : nil
        return value
    }

    /// Call before a command that changes playback.
    func invalidate() {
        key = nil
    }
}
