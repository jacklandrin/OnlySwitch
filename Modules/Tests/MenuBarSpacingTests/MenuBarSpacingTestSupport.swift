import ComposableArchitecture
import Foundation
import Testing
@testable import MenuBarSpacing

/// Yields until the condition holds. The deadline only bounds a failing test; nothing sleeps.
@MainActor
@discardableResult
func waitUntil(
    sourceLocation: SourceLocation = #_sourceLocation, _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(10))
    while condition() == false {
        guard ContinuousClock.now < deadline else {
            Issue.record("Condition not met", sourceLocation: sourceLocation)
            return false
        }
        await Task.yield()
    }
    return true
}

/// Lets queued work run, so that a test can state that something did not happen.
func settle(_ clock: TestClock<Duration>) async {
    for _ in 0..<5 { await clock.advance(by: .zero) }
}

/// Holds callers back until the test opens it.
actor Gate {
    private var isOpen = true
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func close() { isOpen = false }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }

    func pass() async {
        guard isOpen == false else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

/// In-memory stand-in for the processes a restarter would touch. An id names one process, so it stays
/// "not running" after a reopen, as a real id with pid and launch date does.
final class FakeMenuBarApps: Sendable {
    enum Event: Equatable, Sendable { case quit(String), open(String) }

    struct App: Sendable {
        var canRestart = true
        var acceptsQuit = true
        var exitsWhenAsked = true
        /// Results of the reopen attempts, in order; `true` once they are used up.
        var reopenResults: [Bool] = []
        var isRunning = true
        var isOpenAgain = false
    }

    private let apps: LockIsolated<[String: App]>
    private let log = LockIsolated<[Event]>([])

    init(_ apps: [String: App]) { self.apps = LockIsolated(apps) }

    var events: [Event] { log.value }
    func quits(of id: String) -> Int { events.filter { $0 == .quit(id) }.count }
    func opens(of id: String) -> Int { events.filter { $0 == .open(id) }.count }

    /// Apps that exited and are not open again. Must be empty after a run whose apps can be opened.
    var leftClosed: [String] {
        apps.value.filter { $0.value.isRunning == false && $0.value.isOpenAgain == false }.keys.sorted()
    }

    func exit(_ id: String) { apps.withValue { $0[id]?.isRunning = false } }
    func makeStale(_ id: String) { apps.withValue { $0[id]?.canRestart = false } }

    var control: MenuBarAppControl {
        let apps = apps, log = log
        return MenuBarAppControl(
            canRestart: { id in apps.value[id]?.canRestart ?? false },
            terminate: { id in
                log.withValue { $0.append(.quit(id)) }
                return apps.withValue { apps in
                    if apps[id]?.exitsWhenAsked == true { apps[id]?.isRunning = false }
                    return apps[id]?.acceptsQuit ?? false
                }
            },
            isRunning: { id in apps.value[id]?.isRunning ?? false },
            reopen: { id in
                log.withValue { $0.append(.open(id)) }
                return apps.withValue { apps in
                    guard var app = apps[id] else { return false }
                    let opened = app.reopenResults.isEmpty ? true : app.reopenResults.removeFirst()
                    app.isOpenAgain = opened
                    apps[id] = app
                    return opened
                }
            }
        )
    }
}

/// In-memory client. It never reaches preferences, processes or the live client.
final class FakeSpacingClient: Sendable {
    enum Event: Equatable, Sendable { case saveStarted(Int), saved(Int), applied([String]) }
    struct SaveError: Error {}

    let stored: LockIsolated<Int>
    let owners: LockIsolated<MenuBarSpacingOwners>
    let failsSaving = LockIsolated(false)
    let relaunchSucceeds = LockIsolated(true)
    let loadCount = LockIsolated(0)
    let scanCount = LockIsolated(0)
    let relaunchCount = LockIsolated(0)
    let openSettingsCount = LockIsolated(0)
    let loadGate = Gate(), saveGate = Gate(), scanGate = Gate()
    private let log = LockIsolated<[Event]>([])
    private let run = LockIsolated<AsyncStream<MenuBarSpacingReport>.Continuation?>(nil)

    init(stored: Int = 10, owners: MenuBarSpacingOwners = .sample) {
        self.stored = LockIsolated(stored)
        self.owners = LockIsolated(owners)
    }

    var events: [Event] { log.value }
    var startedSaves: [Int] {
        events.compactMap { if case let .saveStarted(value) = $0 { value } else { nil } }
    }
    /// The ids of every request that would have quit apps.
    var applied: [[String]] {
        events.compactMap { if case let .applied(ids) = $0 { ids } else { nil } }
    }

    func report(_ report: MenuBarSpacingReport) { run.value?.yield(report) }

    func finishRun(_ results: [String: MenuBarSpacingResult]) {
        run.value?.yield(.init(total: results.count, results: results, isFinished: true))
        run.value?.finish()
    }

    var client: MenuBarSpacingClient {
        MenuBarSpacingClient(
            load: { [self] in
                loadCount.withValue { $0 += 1 }
                let value = stored.value
                await loadGate.pass()
                return .init(spacing: value, ownAppIsPending: false)
            },
            save: { [self] value in
                log.withValue { $0.append(.saveStarted(value)) }
                await saveGate.pass()
                if failsSaving.value { throw SaveError() }
                stored.setValue(value)
                log.withValue { $0.append(.saved(value)) }
                return .init(spacing: value, ownAppIsPending: true)
            },
            scan: { [self] in
                scanCount.withValue { $0 += 1 }
                await scanGate.pass()
                return owners.value
            },
            apply: { [self] ids in
                let (stream, continuation) = AsyncStream.makeStream(of: MenuBarSpacingReport.self)
                run.setValue(continuation)
                log.withValue { $0.append(.applied(ids)) }
                return stream
            },
            relaunchOwnApp: { [self] in
                relaunchCount.withValue { $0 += 1 }
                return relaunchSucceeds.value
            },
            openPermissionSettings: { [self] in openSettingsCount.withValue { $0 += 1 } }
        )
    }
}

extension MenuBarSpacingApp {
    static func sample(_ id: String, isPending: Bool = true) -> Self {
        .init(id: id, bundleID: "com.example.\(id)", name: id, hasDockIcon: false, isPending: isPending)
    }
}

extension MenuBarSpacingOwners {
    /// "a" and "b" are pending, "c" already uses the spacing.
    static let sample = Self(
        status: .complete, apps: [.sample("a"), .sample("b"), .sample("c", isPending: false)], manualNames: []
    )
}
