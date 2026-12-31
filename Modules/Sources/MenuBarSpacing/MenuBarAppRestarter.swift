import ConcurrencyExtras
import Foundation

/// The process effects of one restart. The app can only be asked to quit; nothing here forces it.
public struct MenuBarAppControl: Sendable {
    /// The id still names a running process whose bundle can be opened again.
    public var canRestart: @Sendable (String) async -> Bool
    public var terminate: @Sendable (String) async -> Bool
    public var isRunning: @Sendable (String) async -> Bool
    public var reopen: @Sendable (String) async -> Bool

    public init(
        canRestart: @escaping @Sendable (String) async -> Bool,
        terminate: @escaping @Sendable (String) async -> Bool,
        isRunning: @escaping @Sendable (String) async -> Bool,
        reopen: @escaping @Sendable (String) async -> Bool
    ) {
        self.canRestart = canRestart
        self.terminate = terminate
        self.isRunning = isRunning
        self.reopen = reopen
    }
}

/// Quits and reopens confirmed apps one after another. A run belongs to this actor, so cancelling its
/// reader (a closed panel, a lost phone) never leaves an app closed.
public actor MenuBarAppRestarter {
    private static let pollInterval = Duration.milliseconds(200)
    private static let exitWait = Duration.seconds(10)
    private static let lateExitWindow = Duration.seconds(60)
    /// After the visible run, apps that have not exited are still watched this long.
    private static let quietWindow = Duration.seconds(600)
    private static let quietPollInterval = Duration.seconds(1)
    private static let reopenRetryDelays: [Duration] = [.seconds(1), .seconds(3), .seconds(10)]
    private static let reopenTimeout = Duration.seconds(15)
    private static let terminationTimeout = Duration.seconds(15)

    /// Time since the restarter was made, and sleeping, on the injected clock.
    private struct Timer: Sendable {
        let elapsed: @Sendable () -> Duration
        /// Returns early only when the sleeping task is cancelled.
        let sleep: @Sendable (Duration) async -> Void

        init<C: Clock>(_ clock: C) where C.Duration == Duration {
            let start = clock.now
            elapsed = { start.duration(to: clock.now) }
            sleep = { try? await clock.sleep(for: $0) }
        }
    }

    private struct Run {
        var report: MenuBarSpacingReport
        /// Apps that did not exit in time, with the moment their window ends.
        var late: [(id: String, deadline: Duration)] = []
        let continuation: AsyncStream<MenuBarSpacingReport>.Continuation

        mutating func set(_ result: MenuBarSpacingResult, for id: String) {
            report.results[id] = result
            continuation.yield(report)
        }
    }

    private let control: MenuBarAppControl
    private let timer: Timer
    private var isRunning = false
    private var isStopping = false
    /// Apps that were asked to quit and are not open again, in the order they were asked.
    private var owed: [String] = []
    /// Still running after the visible run, with the moment the watch ends.
    private var quiet: [String: Duration] = [:]
    private var runTask: Task<Void, Never>?
    private var watchTask: Task<Void, Never>?

    public init(control: MenuBarAppControl, clock: any Clock<Duration>) {
        self.control = control
        timer = Timer(clock)
    }

    /// A request made while a run is in progress is ignored: its stream just finishes.
    public func run(_ ids: [String]) -> AsyncStream<MenuBarSpacingReport> {
        let (stream, continuation) = AsyncStream.makeStream(of: MenuBarSpacingReport.self)
        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        guard isRunning == false, isStopping == false, unique.isEmpty == false else {
            continuation.finish()
            return stream
        }
        isRunning = true
        // Deliberately unstructured: the run must outlive whoever asked for it.
        runTask = Task { await perform(unique, continuation) }
        return stream
    }

    /// One bounded attempt to open an app of an earlier run.
    public func reopen(_ id: String) async -> Bool {
        let control = control
        return await bounded(Self.reopenTimeout) { await control.reopen(id) }
    }

    /// Stops asking apps to quit and lets a reopen in progress finish, for at most 15 seconds.
    /// Returns the apps that still have to be opened by someone else once they have exited.
    public func prepareForTermination() async -> [String] {
        isStopping = true
        let run = runTask, watch = watchTask
        _ = await bounded(Self.terminationTimeout) {
            await run?.value
            await watch?.value
            return true
        }
        return owed
    }

    private func perform(_ ids: [String], _ continuation: AsyncStream<MenuBarSpacingReport>.Continuation) async {
        var run = Run(report: .init(total: ids.count), continuation: continuation)
        for id in ids {
            guard isStopping == false, await control.canRestart(id), isStopping == false else {
                run.set(.skipped, for: id)
                continue
            }
            quiet[id] = nil
            settle(id)
            owed.append(id)
            let requested = timer.elapsed()
            // A rejected request is not repeated, but the app may still exit, so it is watched all the same.
            _ = await control.terminate(id)
            var exited = false
            while true {
                if await control.isRunning(id) == false {
                    exited = true
                    break
                }
                guard isStopping == false, timer.elapsed() - requested < Self.exitWait else { break }
                await timer.sleep(Self.pollInterval)
                await reopenLateExits(&run)
            }
            if exited {
                run.set(await reopenWithRetries(id), for: id)
            } else {
                run.late.append((id, requested + Self.lateExitWindow))
            }
        }
        while true {
            await reopenLateExits(&run)
            guard run.late.isEmpty == false, isStopping == false else { break }
            await timer.sleep(Self.pollInterval)
        }
        isRunning = false
        run.report.isFinished = true
        continuation.yield(run.report)
        continuation.finish()
    }

    /// Exit is checked before the window, so an app that quit while another one was handled is still reopened.
    private func reopenLateExits(_ run: inout Run) async {
        for app in run.late {
            if await control.isRunning(app.id) == false {
                run.late.removeAll { $0.id == app.id }
                run.set(await reopenWithRetries(app.id), for: app.id)
            } else if timer.elapsed() >= app.deadline {
                run.late.removeAll { $0.id == app.id }
                run.set(.stillRunning, for: app.id)
                watchQuietly(app.id)
            }
        }
    }

    private func watchQuietly(_ id: String) {
        quiet[id] = timer.elapsed() + Self.quietWindow
        guard watchTask == nil else { return }
        watchTask = Task { await watch() }
    }

    private func watch() async {
        while quiet.isEmpty == false, isStopping == false {
            await timer.sleep(Self.quietPollInterval)
            for (id, deadline) in quiet {
                if await control.isRunning(id) == false {
                    // A new run may have taken the app over while we were asking.
                    guard quiet.removeValue(forKey: id) != nil else { continue }
                    _ = await reopenWithRetries(id)
                } else if timer.elapsed() >= deadline, quiet.removeValue(forKey: id) != nil {
                    settle(id)
                }
            }
        }
        watchTask = nil
    }

    private func settle(_ id: String) {
        owed.removeAll { $0 == id }
    }

    private func reopenWithRetries(_ id: String) async -> MenuBarSpacingResult {
        var delays = Self.reopenRetryDelays[...]
        while true {
            if await reopen(id) {
                settle(id)
                return .reopened
            }
            // While stopping, the app stays owed, so that the helper tries again.
            guard isStopping == false else { return .couldNotReopen }
            guard let delay = delays.popFirst() else {
                settle(id)
                return .couldNotReopen
            }
            await timer.sleep(delay)
        }
    }

    /// `false` when the operation takes too long. It cannot be cancelled, so it is left behind.
    private func bounded(_ timeout: Duration, _ operation: @escaping @Sendable () async -> Bool) async -> Bool {
        let timer = timer
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let waiting = LockIsolated<CheckedContinuation<Bool, Never>?>(continuation)
            @Sendable func finish(_ value: Bool) {
                waiting.withValue {
                    $0?.resume(returning: value)
                    $0 = nil
                }
            }
            let limit = Task {
                await timer.sleep(timeout)
                finish(false)
            }
            Task {
                finish(await operation())
                limit.cancel()
            }
        }
    }
}
