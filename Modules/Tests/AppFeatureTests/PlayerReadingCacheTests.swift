import Foundation
import Testing
@testable import AppFeature

@MainActor
struct PlayerReadingCacheTests {
    private final class Player {
        var title = "A"
        var readCount = 0
        var uptime: TimeInterval = 100
    }

    private let player = Player()
    private let cache: PlayerReadingCache<String>

    init() {
        cache = PlayerReadingCache(lifetime: 10, settlingTime: 2, uptime: { [player] in player.uptime })
    }

    private func read(pid: pid_t = 1, notifications: Int = 0) -> String {
        cache.value(for: .init(processIdentifier: pid, notificationCount: notifications), isReliable: { !$0.isEmpty }) {
            player.readCount += 1
            return player.title
        }
    }

    /// Reads until the cache trusts the player again.
    private func settle(pid: pid_t = 1, notifications: Int = 0) {
        _ = read(pid: pid, notifications: notifications)
        player.uptime += 2
        _ = read(pid: pid, notifications: notifications)
        player.readCount = 0
    }

    @Test func aSettledReadingIsReusedUntilItExpires() {
        settle()
        player.title = "B"
        player.uptime += 9.9
        #expect(read() == "A")
        #expect(player.readCount == 0)
        player.uptime += 0.1
        #expect(read() == "B")
        #expect(player.readCount == 1)
    }

    @Test(arguments: [(pid_t(1), 1), (pid_t(2), 0)])
    func aNotificationOrRelaunchReadsAgainUntilThePlayerSettles(pid: pid_t, notifications: Int) {
        settle()
        // A player can briefly report its old track after it posted the change.
        #expect(read(pid: pid, notifications: notifications) == "A")
        player.uptime += 1
        player.title = "B"
        #expect(read(pid: pid, notifications: notifications) == "B")
        #expect(player.readCount == 2)
        player.uptime += 1
        _ = read(pid: pid, notifications: notifications)
        player.uptime += 1
        _ = read(pid: pid, notifications: notifications)
        #expect(player.readCount == 3)
    }

    @Test func aCommandReadsAgainUntilThePlayerSettles() {
        settle()
        cache.invalidate()
        #expect(read() == "A")
        player.uptime += 1
        player.title = "B"
        #expect(read() == "B")
    }

    @Test func aFailedReadingIsNotKept() {
        settle()
        player.uptime += 10
        player.title = ""
        #expect(read() == "")
        player.title = "A"
        #expect(read() == "A")
        #expect(player.readCount == 2)
        #expect(read() == "A")
        #expect(player.readCount == 2)
    }
}
