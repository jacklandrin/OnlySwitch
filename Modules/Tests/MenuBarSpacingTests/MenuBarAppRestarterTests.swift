import ComposableArchitecture
import Foundation
import Testing
@testable import MenuBarSpacing

@MainActor
struct MenuBarAppRestarterTests {
    private let clock = TestClock()

    /// Reads a run's reports in its own task, which a test can cancel like a closed panel would.
    private final class Consumer: Sendable {
        let reports = LockIsolated<[MenuBarSpacingReport]>([])
        let isDone = LockIsolated(false)
        let task: Task<Void, Never>

        init(_ restarter: MenuBarAppRestarter, _ ids: [String]) {
            task = Task { [reports, isDone] in
                for await report in await restarter.run(ids) { reports.withValue { $0.append(report) } }
                isDone.setValue(true)
            }
        }

        var results: [String: MenuBarSpacingResult] { reports.value.last?.results ?? [:] }
    }

    private func restarter(_ apps: FakeMenuBarApps) -> MenuBarAppRestarter {
        MenuBarAppRestarter(control: apps.control, clock: clock)
    }

    /// Advances in polling steps until the condition holds.
    private func drive(
        limit: Duration = .seconds(200), sourceLocation: SourceLocation = #_sourceLocation,
        until condition: () -> Bool
    ) async {
        var elapsed = Duration.zero
        await settle(clock)
        while condition() == false {
            guard elapsed < limit else {
                Issue.record("Condition not met within \(limit)", sourceLocation: sourceLocation)
                return
            }
            await clock.advance(by: .milliseconds(200))
            elapsed += .milliseconds(200)
        }
    }

    // MARK: - Quit and reopen

    @Test func appsAreRestartedOneAfterAnother() async throws {
        let apps = FakeMenuBarApps(["a": .init(), "b": .init()])
        let consumer = Consumer(restarter(apps), ["a", "b"])
        await drive { consumer.isDone.value }

        #expect(apps.events == [.quit("a"), .open("a"), .quit("b"), .open("b")])
        let last = try #require(consumer.reports.value.last)
        #expect(last == .init(total: 2, results: ["a": .reopened, "b": .reopened], isFinished: true))
        #expect(consumer.reports.value.allSatisfy { $0.total == 2 })
        #expect(consumer.reports.value.filter(\.isFinished).count == 1)
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func nextAppWaitsUntilThePreviousOneIsOpenAgain() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init()])
        let consumer = Consumer(restarter(apps), ["a", "b"])
        await drive { apps.quits(of: "a") == 1 }
        await clock.advance(by: .seconds(5))
        #expect(apps.events == [.quit("a")])
        apps.exit("a")
        await drive { consumer.isDone.value }
        #expect(apps.events == [.quit("a"), .open("a"), .quit("b"), .open("b")])
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func onlyRequestedAppsAreTouched() async {
        let apps = FakeMenuBarApps(["a": .init(), "b": .init()])
        let consumer = Consumer(restarter(apps), ["b"])
        await drive { consumer.isDone.value }
        #expect(apps.events == [.quit("b"), .open("b")])
    }

    @Test func emptyRequestTouchesNothingAndDoesNotBlockTheNextRun() async {
        let apps = FakeMenuBarApps(["a": .init()])
        let restarter = restarter(apps)
        let empty = Consumer(restarter, [])
        await drive { empty.isDone.value }
        #expect(apps.events.isEmpty)
        let next = Consumer(restarter, ["a"])
        await drive { next.isDone.value }
        #expect(next.results == ["a": .reopened])
    }

    @Test func repeatedIDIsQuitOnce() async {
        let apps = FakeMenuBarApps(["a": .init()])
        let consumer = Consumer(restarter(apps), ["a", "a"])
        await drive { consumer.isDone.value }
        #expect(apps.quits(of: "a") == 1)
        #expect(consumer.results == ["a": .reopened])
    }

    // MARK: - Apps that must not be quit

    /// `canRestart` is false for a missing bundle and for an id that no longer matches its process.
    @Test func appThatCannotBeRestartedIsSkippedWithoutQuitting() async {
        let apps = FakeMenuBarApps(["missingBundle": .init(canRestart: false), "b": .init()])
        let consumer = Consumer(restarter(apps), ["missingBundle", "stale", "b"])
        await drive { consumer.isDone.value }
        #expect(apps.events == [.quit("b"), .open("b")])
        #expect(consumer.results == ["missingBundle": .skipped, "stale": .skipped, "b": .reopened])
    }

    @Test func idIsCheckedAgainRightBeforeItsQuitRequest() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init()])
        let consumer = Consumer(restarter(apps), ["a", "b"])
        await drive { apps.quits(of: "a") == 1 }
        apps.makeStale("b")
        apps.exit("a")
        await drive { consumer.isDone.value }
        #expect(apps.quits(of: "b") == 0)
        #expect(consumer.results == ["a": .reopened, "b": .skipped])
    }

    // MARK: - Apps that do not exit at once

    @Test func appThatNeverExitsIsAskedOnceAndLeftRunning() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false)])
        let consumer = Consumer(restarter(apps), ["a"])
        await drive { apps.quits(of: "a") == 1 }
        await clock.advance(by: .seconds(55))
        #expect(consumer.isDone.value == false)
        await drive { consumer.isDone.value }
        #expect(apps.events == [.quit("a")])
        #expect(consumer.results == ["a": .stillRunning])
    }

    @Test func refusingAppDelaysTheNextOneByTenSecondsOnly() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init()])
        let consumer = Consumer(restarter(apps), ["a", "b"])
        await drive { apps.quits(of: "a") == 1 }
        await clock.advance(by: .seconds(9))
        #expect(apps.quits(of: "b") == 0)
        await drive(limit: .seconds(30)) { apps.opens(of: "b") == 1 }
        await drive { consumer.isDone.value }
        #expect(consumer.results == ["a": .stillRunning, "b": .reopened])
        #expect(apps.quits(of: "a") == 1)
    }

    @Test func rejectedQuitRequestIsNotRepeated() async {
        let apps = FakeMenuBarApps(["a": .init(acceptsQuit: false, exitsWhenAsked: false)])
        let consumer = Consumer(restarter(apps), ["a"])
        await drive { consumer.isDone.value }
        #expect(apps.events == [.quit("a")])
        #expect(consumer.results == ["a": .stillRunning])
    }

    @Test func appThatExitsDespiteARejectedRequestIsReopened() async {
        let apps = FakeMenuBarApps(["a": .init(acceptsQuit: false)])
        let consumer = Consumer(restarter(apps), ["a"])
        await drive { consumer.isDone.value }
        #expect(consumer.results == ["a": .reopened])
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func lateExitIsReopened() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init()])
        let consumer = Consumer(restarter(apps), ["a", "b"])
        await drive { apps.opens(of: "b") == 1 }
        await clock.advance(by: .seconds(25))
        #expect(apps.opens(of: "a") == 0)
        apps.exit("a")
        await drive { consumer.isDone.value }
        #expect(apps.opens(of: "a") == 1)
        #expect(consumer.results == ["a": .reopened, "b": .reopened])
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func eachAppIsWatchedForSixtySecondsAfterItsOwnRequest() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init(exitsWhenAsked: false)])
        let consumer = Consumer(restarter(apps), ["a", "b"])
        await drive { apps.quits(of: "b") == 1 }
        // More than 60 s after a's request, less than 60 s after b's.
        await clock.advance(by: .seconds(55))
        #expect(consumer.isDone.value == false)
        apps.exit("b")
        await drive { consumer.isDone.value }
        #expect(consumer.results == ["a": .stillRunning, "b": .reopened])
        #expect(apps.leftClosed.isEmpty)
    }

    /// Eight refusing apps take 80 s, so a's 60 s are over before the final watch even starts.
    @Test func exitDuringALongRunIsReopenedEvenAfterItsWindow() async {
        let ids = ["a", "b", "c", "d", "e", "f", "g", "h"]
        let apps = FakeMenuBarApps(Dictionary(uniqueKeysWithValues: ids.map { ($0, .init(exitsWhenAsked: false)) }))
        let consumer = Consumer(restarter(apps), ids)
        await drive { apps.quits(of: "c") == 1 }
        apps.exit("a")
        await drive { consumer.isDone.value }
        #expect(consumer.results["a"] == .reopened)
        #expect(apps.leftClosed.isEmpty)
        #expect(ids.allSatisfy { apps.quits(of: $0) == 1 })
    }

    // MARK: - Reopening

    /// The control answers `true` without opening anything when the same bundle already runs again.
    @Test func appThatRelaunchedItselfCountsAsReopened() async {
        let apps = FakeMenuBarApps(["a": .init(reopenResults: [true])])
        let consumer = Consumer(restarter(apps), ["a"])
        await drive { consumer.isDone.value }
        #expect(apps.opens(of: "a") == 1)
        #expect(consumer.results == ["a": .reopened])
    }

    @Test func failedReopenIsRetriedAfterOneSecond() async {
        let apps = FakeMenuBarApps(["a": .init(reopenResults: [false, true])])
        let consumer = Consumer(restarter(apps), ["a"])
        await drive { apps.opens(of: "a") == 1 }
        await clock.advance(by: .milliseconds(700))
        #expect(apps.opens(of: "a") == 1)
        await drive { consumer.isDone.value }
        #expect(apps.opens(of: "a") == 2)
        #expect(consumer.results == ["a": .reopened])
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func reopenThatKeepsFailingIsReportedAndTheRunGoesOn() async {
        let apps = FakeMenuBarApps(["a": .init(reopenResults: [false, false, false, false]), "b": .init()])
        let consumer = Consumer(restarter(apps), ["a", "b"])
        await drive { consumer.isDone.value }
        #expect(apps.opens(of: "a") == 4)
        #expect(consumer.results == ["a": .couldNotReopen, "b": .reopened])
    }

    @Test func lateExitAlsoGetsAReopenRetry() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false, reopenResults: [false, true])])
        let consumer = Consumer(restarter(apps), ["a"])
        await drive { apps.quits(of: "a") == 1 }
        await clock.advance(by: .seconds(20))
        apps.exit("a")
        await drive { consumer.isDone.value }
        #expect(consumer.results == ["a": .reopened])
        #expect(apps.leftClosed.isEmpty)
    }

    // MARK: - Ownership

    @Test func cancelledConsumerNeverLeavesAnAppClosed() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init()])
        let consumer = Consumer(restarter(apps), ["a", "b"])
        await drive { apps.quits(of: "a") == 1 }
        consumer.task.cancel()
        await consumer.task.value
        apps.exit("a")
        await drive { apps.opens(of: "b") == 1 }
        #expect(apps.events == [.quit("a"), .open("a"), .quit("b"), .open("b")])
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func cancelledConsumerDoesNotStopTheReopenRetry() async {
        let apps = FakeMenuBarApps(["a": .init(reopenResults: [false, true])])
        let consumer = Consumer(restarter(apps), ["a"])
        await drive { apps.opens(of: "a") == 1 }
        consumer.task.cancel()
        await consumer.task.value
        await drive { apps.opens(of: "a") == 2 }
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func cancelledConsumerDoesNotStopTheLateWatch() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false)])
        let consumer = Consumer(restarter(apps), ["a"])
        await drive { apps.quits(of: "a") == 1 }
        await clock.advance(by: .seconds(20))
        consumer.task.cancel()
        await consumer.task.value
        await clock.advance(by: .seconds(10))
        apps.exit("a")
        await drive { apps.opens(of: "a") == 1 }
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func runNeedsNoConsumer() async {
        let apps = FakeMenuBarApps(["a": .init()])
        let restarter = restarter(apps)
        _ = await restarter.run(["a"])
        await drive { apps.opens(of: "a") == 1 }
        #expect(apps.leftClosed.isEmpty)
    }

    @Test func secondRunIsIgnoredUntilTheFirstEnds() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init()])
        let restarter = restarter(apps)
        let first = Consumer(restarter, ["a"])
        await drive { apps.quits(of: "a") == 1 }
        let second = Consumer(restarter, ["a", "b"])
        await waitUntil { second.isDone.value }
        #expect(second.reports.value.isEmpty)

        apps.exit("a")
        await drive { first.isDone.value }
        #expect(apps.events == [.quit("a"), .open("a")])

        let third = Consumer(restarter, ["b"])
        await drive { third.isDone.value }
        #expect(third.results == ["b": .reopened])
    }

    @Test func runStaysExclusiveAfterItsConsumerIsCancelled() async {
        let apps = FakeMenuBarApps(["a": .init(exitsWhenAsked: false), "b": .init()])
        let restarter = restarter(apps)
        let first = Consumer(restarter, ["a"])
        await drive { apps.quits(of: "a") == 1 }
        first.task.cancel()
        await first.task.value
        let second = Consumer(restarter, ["b"])
        await waitUntil { second.isDone.value }
        #expect(apps.quits(of: "b") == 0)
        apps.exit("a")
        await drive { apps.opens(of: "a") == 1 }
        #expect(apps.leftClosed.isEmpty)
    }
}
