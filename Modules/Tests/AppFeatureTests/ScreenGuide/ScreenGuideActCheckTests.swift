import ApplicationServices
import ComposableArchitecture
import Foundation
@testable import ScreenGuide
import Testing
@testable import AppFeature

/// How long the engine looks for a result after a step. No test waits: the clock jumps, and things happen on the way.
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActCheckTests {
    private let ax = FakeAX()
    private let clock = JumpingClock()
    private let run = UUID()
    /// The engine asks for the windows once per reading.
    private let readings = LockIsolated(0)
    private static let window = CGRect(x: 0, y: 0, width: 800, height: 600)
    private static let quick: [Duration] = [.milliseconds(50), .milliseconds(100), .milliseconds(100)]
    private static let long = [Duration](repeating: .milliseconds(250), count: 7)

    /// 1 is the window with a button (2) and a text area (3); 10 is the menu bar with one command (14).
    init() {
        ax.put(0, kAXWindowsAttribute, .nodes([1]))
        ax.put(0, kAXMenuBarAttribute, .node(10))
        ax.add(1, kAXWindowRole, "Untitled", in: 99, frame: Self.window)
        ax.add(2, kAXButtonRole, "New", in: 1, actions: ["AXPress"])
        ax.add(3, kAXTextAreaRole, "Body", in: 1, settable: [kAXValueAttribute, kAXFocusedAttribute])
        ax.put(3, kAXValueAttribute, .text("ab"))
        ax.put(3, kAXNumberOfCharactersAttribute, .number(2))
        ax.put(3, kAXSelectedTextRangeAttribute, .range(2..<2))
        ax.add(10, kAXMenuBarRole, in: 99)
        ax.add(11, kAXMenuBarItemRole, "Apple", in: 10)
        ax.add(12, kAXMenuBarItemRole, "File", in: 10)
        ax.add(13, kAXMenuRole, in: 12)
        ax.add(14, kAXMenuItemRole, "Export…", in: 13, actions: ["AXPress"])
    }

    /// `answer` is what the Accessibility call returns, `during` what the app does before it answers.
    private func perform(
        _ name: String, _ operation: ScreenGuideOperation, answer: AXError = .success,
        during: @escaping @Sendable (ScreenGuideActEngine<FakeAX>) -> Void = { _ in },
        later: [(at: Duration, happens: @Sendable (ScreenGuideActEngine<FakeAX>) -> Void)] = []
    ) async throws -> ScreenGuideStepResult {
        let engine = ScreenGuideActEngine(
            backend: ax,
            windows: { [readings] _ in
                readings.withValue { $0 += 1 }
                return [ScreenGuideWindows.Window(id: 7, frame: Self.window)]
            },
            environment: {
                ScreenGuideActEnvironment(
                    targetPID: $0, frontPID: 42, bundleID: "com.apple.TextEdit", ownBundleID: "own", isTrusted: true, isSecureInputOn: false
                )
            },
            clock: clock
        )
        let element = try #require(
            try await engine.observe(run: run, generation: 1, pid: 42).elements.first { $0.facts.name == name }
        )
        let step = ScreenGuideStep(generation: 1, elementID: element.id, operation: operation, facts: element.facts)
        for event in later { clock.schedule(at: event.at) { event.happens(engine) } }
        // Only what is read after the call counts.
        ax.react.setValue { [readings] _, _ in
            readings.setValue(0)
            during(engine)
            return answer
        }
        return await engine.perform(run: run, step: step, pid: 42)
    }

    // MARK: Pressed and answered

    /// A calculator's keys never change themselves. Waiting two seconds for each made every sum slow.
    @Test(arguments: [("New", ScreenGuideOperation.press), ("Export…", .choose)])
    func anUnchangedControlIsLeftAfterAQuarterOfASecond(name: String, operation: ScreenGuideOperation) async throws {
        #expect(try await perform(name, operation) == .performed(.unconfirmed))
        #expect(clock.slept == Self.quick)
        #expect(clock.elapsed == .milliseconds(250))
        #expect(readings.value == 4)
    }

    @Test func aChangeAtOnceNeedsNoSleep() async throws {
        let result = try await perform("New", .press, during: { [ax] _ in ax.put(2, kAXTitleAttribute, .text("Newer")) })
        #expect(result == .performed(.changed))
        #expect(clock.slept.isEmpty)
        #expect(readings.value == 1)
    }

    @Test(arguments: [(30, 50), (120, 150), (200, 250)])
    func aChangeIsReportedAtTheNextReading(change: Int, reported: Int) async throws {
        let result = try await perform("New", .press, later: [
            (.milliseconds(change), { [ax] _ in ax.put(2, kAXTitleAttribute, .text("Newer")) }),
        ])
        #expect(result == .performed(.changed))
        #expect(clock.elapsed == .milliseconds(reported))
    }

    /// Why the wait is not shorter: the next step must not be aimed at a window that a sheet is about to cover.
    @Test(arguments: [("New", ScreenGuideOperation.press), ("Export…", .choose)])
    func aSheetThatComesLateIsStillSeen(name: String, operation: ScreenGuideOperation) async throws {
        let result = try await perform(name, operation, later: [
            (.milliseconds(200), { [ax] _ in ax.add(6, kAXSheetRole, in: 1) }),
        ])
        #expect(result == .performed(.windowChanged))
        #expect(clock.slept == Self.quick)
    }

    // MARK: Readings that differ

    /// One point is too little to count as a change, but the app is still busy with something.
    private func moves(at times: [Int]) -> [(at: Duration, happens: @Sendable (ScreenGuideActEngine<FakeAX>) -> Void)] {
        times.enumerated().map { index, time in
            let x: CGFloat = index.isMultiple(of: 2) ? 21 : 20
            return (.milliseconds(time), { [ax] _ in ax.put(2, kAXPositionAttribute, .point(CGPoint(x: x, y: 20))) })
        }
    }

    @Test func aButtonThatNeverSettlesIsWatchedForTwoSecondsAtMost() async throws {
        let everyReading = [50, 150] + Array(stride(from: 250, through: 5000, by: 250))
        #expect(try await perform("New", .press, later: moves(at: everyReading)) == .performed(.unconfirmed))
        #expect(clock.slept == Self.quick + Self.long)
        #expect(clock.elapsed == .seconds(2))
        #expect(readings.value == 11)
    }

    /// The readings at 150 and 250 ms differ, those at 250 and 500 ms do not.
    @Test func theWaitEndsWhenTheButtonHasSettled() async throws {
        #expect(try await perform("New", .press, later: moves(at: [200])) == .performed(.unconfirmed))
        #expect(clock.slept == Self.quick + [.milliseconds(250)])
    }

    @Test func aChangeAfterUnsettledReadingsIsReported() async throws {
        let sheet: @Sendable (ScreenGuideActEngine<FakeAX>) -> Void = { [ax] _ in ax.add(6, kAXSheetRole, in: 1) }
        let result = try await perform("New", .press, later: moves(at: [200, 400]) + [(.milliseconds(600), sheet)])
        #expect(result == .performed(.windowChanged))
        #expect(clock.elapsed == .milliseconds(750))
    }

    /// No answer proves nothing, so two silences do not count as a control that has settled.
    @Test func aControlThatStaysSilentIsWatchedForTwoSeconds() async throws {
        let result = try await perform("New", .press, during: { [ax] _ in ax.silent.setValue([2]) })
        #expect(result == .performed(.unconfirmed))
        #expect(clock.slept == Self.quick + Self.long)
        #expect(clock.elapsed == .seconds(2))
    }

    // MARK: The long wait

    /// An app that is slow to answer may be just as slow to do it.
    @Test(arguments: [AXError.cannotComplete, .failure])
    func aCallWithoutSuccessKeepsTheLongWait(answer: AXError) async throws {
        #expect(try await perform("New", .press, answer: answer) == .unanswered(.unconfirmed))
        #expect(clock.slept == Self.long)
        #expect(clock.elapsed == .milliseconds(1750))
        #expect(readings.value == 8)
    }

    @Test func aSlowAppsLateChangeIsStillSeen() async throws {
        let result = try await perform("New", .press, answer: .cannotComplete, later: [
            (.milliseconds(1700), { [ax] _ in ax.put(2, kAXTitleAttribute, .text("Newer")) }),
        ])
        #expect(result == .unanswered(.changed))
        #expect(clock.slept == Self.long)
    }

    /// Here something is expected to be seen, so its absence is worth waiting for.
    @Test(arguments: [ScreenGuideOperation.insertText("c"), .focus, .reveal, .page(up: false)])
    func textFocusAndScrollingKeepTheLongWait(operation: ScreenGuideOperation) async throws {
        #expect(try await perform("Body", operation) == .performed(.unconfirmed))
        #expect(clock.slept == Self.long)
        #expect(readings.value == 8)
    }

    @Test func textThatArrivesLateIsStillSeen() async throws {
        let result = try await perform("Body", .insertText("c"), later: [
            (.milliseconds(1700), { [ax] _ in ax.put(3, kAXValueAttribute, .text("abc")) }),
        ])
        #expect(result == .performed(.textMatches))
        #expect(clock.elapsed == .milliseconds(1750))
    }

    /// Nothing was done, so there is nothing to look for.
    @Test func aRefusalIsNotWaitedFor() async throws {
        #expect(try await perform("New", .press, answer: .actionUnsupported) == .performed(.failed))
        #expect(clock.slept.isEmpty)
    }

    // MARK: Stopping

    /// The first sleep of the quick and of the long wait.
    @Test(arguments: [(AXError.success, 50), (.cannotComplete, 250)])
    func aStoppedRunSleepsNoMore(answer: AXError, firstSleep: Int) async throws {
        let run = run
        let result = try await perform("New", .press, answer: answer, later: [(.milliseconds(30), { $0.stop(run) })])
        #expect(result == (answer == .success ? .performed(.unconfirmed) : .unanswered(.unconfirmed)))
        #expect(clock.slept == [.milliseconds(firstSleep)])
    }

    @Test func aRunStoppedDuringTheCallDoesNotSleepAtAll() async throws {
        let run = run
        #expect(try await perform("New", .press, during: { $0.stop(run) }) == .performed(.unconfirmed))
        #expect(clock.slept.isEmpty)
    }

    /// The step runs in a task of its own, so that the test itself is not cancelled.
    @Test(arguments: [(AXError.success, 50), (.cannotComplete, 250)])
    func aCancelledTaskSleepsNoMore(answer: AXError, firstSleep: Int) async throws {
        let task = Task {
            try await perform("New", .press, answer: answer, later: [
                // Runs inside the sleep, which belongs to the task of the step.
                (.milliseconds(30), { _ in withUnsafeCurrentTask { $0?.cancel() } }),
            ])
        }
        #expect(try await task.value == (answer == .success ? .performed(.unconfirmed) : .unanswered(.unconfirmed)))
        #expect(clock.slept == [.milliseconds(firstSleep)])
    }
}

/// Never waits. Each sleep moves the time on, lets happen what was planned for it, and is written down.
private final class JumpingClock: Clock {
    struct Instant: InstantProtocol {
        var offset: Duration = .zero
        func advanced(by duration: Duration) -> Self { Self(offset: offset + duration) }
        func duration(to other: Self) -> Duration { other.offset - offset }
        static func < (left: Self, right: Self) -> Bool { left.offset < right.offset }
    }

    private struct State {
        var now = Instant()
        var slept: [Duration] = []
        var events: [(at: Duration, happens: @Sendable () -> Void)] = []
    }

    /// Far more than any wait needs. Ends one that would otherwise go on for ever.
    private static let maximumSleeps = 50
    private let state = LockIsolated(State())

    var now: Instant { state.withValue { $0.now } }
    var minimumResolution: Duration { .zero }
    var slept: [Duration] { state.withValue { $0.slept } }
    var elapsed: Duration { now.offset }

    func schedule(at time: Duration, _ happens: @escaping @Sendable () -> Void) {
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
        for event in due { event.happens() }
        try Task.checkCancellation()
        if slept.count >= Self.maximumSleeps { throw CancellationError() }
    }
}
