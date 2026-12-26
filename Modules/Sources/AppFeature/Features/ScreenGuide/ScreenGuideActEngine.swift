import ApplicationServices
import Dispatch
import Extensions
import os
import ScreenGuide

/// Holds the references to another app's controls and is the only place that acts on them.
actor ScreenGuideActEngine<Backend: ScreenGuideAXBackend> {
    typealias Walker = ScreenGuideAXWalker<Backend>

    struct Observed {
        /// What was done since the window was read. Only the same kind may follow, and nothing follows a click.
        enum Deed { case none, control, drawing, click }

        var run: UUID
        var generation: Int
        var pid: pid_t
        var root: Walker.Root
        /// Those that were not used yet.
        var entries: [Int: Walker.Entry]
        /// All of them, to know what surrounds a control under the pointer.
        var known: [Backend.Node: Walker.Entry]
        var title: String
        /// What the listed controls and texts of the window said.
        var window: [ScreenGuideElementFacts]
        var listsMenus: Bool
        var deed = Deed.none
        /// Pointer steps have no control that could be used up.
        var pointerSteps: Set<Int> = []
    }

    /// Accessibility calls block, which the shared threads of Swift concurrency must not.
    private let queue = DispatchSerialQueue(label: "jacklandrin.OnlySwitch.ScreenGuideActEngine")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    let backend: Backend
    let windows: @Sendable (pid_t) async -> [ScreenGuideWindows.Window]
    let environment: @Sendable (pid_t) async -> ScreenGuideActEnvironment
    let clock: any Clock<Duration>
    /// Nil where there is no pointer to use.
    let pointer: ScreenGuidePointerTools?
    /// Outside the actor, so stopping does not wait for a call that is under way.
    private let stopped = OSAllocatedUnfairLock<Set<UUID>>(initialState: [])
    var observed: Observed?
    /// The run whose pointer step is under way. Awaiting lets other calls in, and none of them may act or start over then.
    var gesture: UUID?
    var gestureWaiters: [CheckedContinuation<Void, Never>] = []

    static var windowBudget: Duration { .milliseconds(2500) }
    private static var menuBudget: Duration { .milliseconds(1000) }
    private static var checkInterval: Duration { .milliseconds(250) }
    private static var checks: [Duration] { Array(repeating: checkInterval, count: 7) }
    /// After a press that was answered. They add up to one interval, the least a sheet is given to appear.
    private static var quickChecks: [Duration] { [.milliseconds(50), .milliseconds(100), .milliseconds(100)] }

    /// What one reading after a step saw.
    private struct Reading: Equatable {
        var windowChanged: Bool
        var after: ScreenGuideElementFacts?
    }

    init(
        backend: Backend, windows: @escaping @Sendable (pid_t) async -> [ScreenGuideWindows.Window],
        environment: @escaping @Sendable (pid_t) async -> ScreenGuideActEnvironment, clock: any Clock<Duration> = ContinuousClock(),
        pointer: ScreenGuidePointerTools? = nil
    ) {
        self.backend = backend; self.windows = windows; self.environment = environment; self.clock = clock; self.pointer = pointer
    }

    nonisolated func stop(_ run: UUID) {
        stopped.withLock { _ = $0.insert(run) }
        Task { await forget(run) }
    }

    private func forget(_ run: UUID) { if observed?.run == run { observed = nil } }

    nonisolated func isStopped(_ run: UUID) -> Bool { stopped.withLock { $0.contains(run) } }
    nonisolated func isOver(_ run: UUID) -> Bool { Task.isCancelled || isStopped(run) }

    /// Without a picture. Replaces every reference of the previous observation.
    func observe(run: UUID, generation: Int, pid: pid_t) async throws -> ScreenGuideObservation {
        try await waitForGesture()
        observed = nil
        let surroundings = await environment(pid)
        if let block = ScreenGuideActPolicy.block(in: surroundings) { throw ScreenGuideActEnd.blocked(block) }
        // Decided before anything is read: a browser's menus are never asked for.
        let listsMenus = ScreenGuideActPolicy.listsMenus(bundleID: surroundings.bundleID)
        let walker = Walker(backend: backend, pid: pid)
        var timings = ScreenGuideTimings()
        let windowTime = screenGuideStopwatch(clock)
        let onScreen = await windows(pid)
        guard let root = try? walker.root(in: onScreen) else { throw ScreenGuideActEnd.windowUnavailable }
        let window = walker.windowEntries(root, includesMenus: listsMenus, until: .now + Self.windowBudget)
        timings.add(.window, windowTime())
        let menuTime = screenGuideStopwatch(clock)
        let menus = listsMenus ? walker.menuEntries(until: .now + Self.menuBudget) : []
        if listsMenus { timings.add(.menus, menuTime()) }
        Logger.screenGuide.notice("Act look timings: \(timings.summary, privacy: .public)")
        if isOver(run) { throw ScreenGuideActEnd.stopped }
        let all = (window.entries + menus).enumerated().map { (id: $0.offset + 1, entry: $0.element.0, facts: $0.element.1) }
        let title = walker.title(of: root.window)
        observed = Observed(
            run: run, generation: generation, pid: pid, root: root,
            entries: Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.entry) }),
            known: Dictionary(all.map { ($0.entry.node, $0.entry) }, uniquingKeysWith: { first, _ in first }),
            title: title, window: window.entries.map { $0.1 }, listsMenus: listsMenus
        )
        return ScreenGuideObservation(
            windowID: root.screenWindow.id, windowFrame: root.screenWindow.frame, windowTitle: title,
            elements: all.map { ScreenGuideActElement(id: $0.id, facts: $0.facts) }, isPartial: window.isPartial,
            bundleID: surroundings.bundleID, hasWebArea: window.hasWebArea
        )
    }

    /// At most one change, attempted at most once.
    func perform(run: UUID, step: ScreenGuideStep, pid: pid_t) async -> ScreenGuideStepResult {
        if step.operation.isPointer { return await performPointer(run: run, step: step, pid: pid) }
        guard gesture == nil, let observed, observed.run == run, observed.generation == step.generation,
              [.none, .control].contains(observed.deed) else { return isOver(run) ? .skipped : .stale }
        self.observed?.deed = .control
        // The display of a calculator changes with each key. What a dialog says now is judged below, as before every step.
        let isLaterPress = observed.deed == .control && step.operation == .press
        // One attempt per control and observation, whatever comes of it. Taken before anything is waited for.
        let used = self.observed?.entries.removeValue(forKey: step.elementID)
        // The others stay only after a result that lets the next step follow.
        var goesOn = false
        defer {
            if !goesOn, self.observed?.run == run, self.observed?.generation == step.generation { self.observed = nil }
        }
        guard var entry = used else { return isOver(run) ? .skipped : .stale }
        let walker = Walker(backend: backend, pid: pid)
        switch await reopened(entry, for: step, run: run, in: observed, walker: walker) {
        case .notNeeded: break
        case let .found(item): entry = item
        case .impossible: return isOver(run) ? .skipped : .handOver(.opensMenu)
        }
        let onScreen = await windows(pid)
        let surroundings = await environment(pid)
        // Nothing from here to the call can wait. If another app comes to the front meanwhile, the run is stopped.
        guard (try? walker.root(in: onScreen)) == observed.root,
              case let .found(facts, _) = walker.facts(of: entry, in: observed.root),
              ScreenGuideActStepCheck.isUnchanged(step.facts, facts, for: step.operation, ignoresDialog: isLaterPress) else { return isOver(run) ? .skipped : .stale }
        if let block = ScreenGuideActPolicy.block(in: surroundings) { return .refused(block) }
        let mayDelete = step.mayDelete && !ScreenGuideActPolicy.isBrowserOrUnknown(bundleID: surroundings.bundleID)
        switch ScreenGuideActPolicy.verdict(for: step.operation, on: facts, targetPID: pid, mayDelete: mayDelete) {
        // Something that was not said when the user confirmed it, or when it was let run by itself.
        case let .allow(warnings): guard step.hasConfirmed(warnings) else { return .stale }
        case let .handOver(reason): return .handOver(reason)
        case let .block(block): return .refused(block)
        }
        guard !isOver(run) else { return .skipped }
        if step.operation == .press, facts.isDisabledItem {
            // After another step of the reply, the window is no longer what it was.
            guard observed.deed == .none else { return .stale }
            return await clickItem(run: run, step: step, facts: facts, entry: entry, observed: observed)
        }
        // Return goes to the field with the cursor. Placing it may put another text into the field, which nobody confirmed.
        if step.operation == .submit, !facts.isFocused, facts.isFocusSettable {
            _ = backend.focus(entry.node)
            guard case let .found(focused, _) = walker.facts(of: entry, in: observed.root), !isOver(run),
                  ScreenGuideActStepCheck.isUnchanged(step.facts, focused, for: step.operation) else { return isOver(run) ? .skipped : .stale }
        }
        var timings = ScreenGuideTimings()
        defer { Logger.screenGuide.notice("Act step timings: \(timings.summary, privacy: .public)") }
        let performTime = screenGuideStopwatch(clock)
        let error = act(step.operation, on: entry.node, facts)
        timings.add(.perform, performTime())
        Logger.screenGuide.notice("Act step: \(step.operation.logName, privacy: .public), AX \(error.rawValue, privacy: .public)")
        guard Self.mayHaveHappened(error) else {
            // Only for the first step of a look: after another one, the window is no longer what it was.
            guard observed.deed == .none, Self.isUnsupported(error) else {
                // After a new look, the wheel may do it.
                return step.operation.isScrolling && Self.isUnsupported(error) ? .stale : .performed(.failed)
            }
            if step.operation.isScrolling { return await scrollInstead(run: run, step: step, facts: facts, entry: entry, observed: observed) }
            guard step.operation == .press else { return .performed(.failed) }
            return await clickInstead(run: run, step: step, facts: facts, entry: entry, observed: observed)
        }
        let checkTime = screenGuideStopwatch(clock)
        let outcome = await check(
            step.operation, answered: error == .success, entry: entry, before: facts, root: observed.root, walker: walker, run: run
        )
        timings.add(.check, checkTime())
        goesOn = ScreenGuideActBatch.continues(after: step.operation, outcome: outcome, wasAnswered: error == .success)
        return error == .success ? .performed(outcome) : .unanswered(outcome)
    }

    private func act(_ operation: ScreenGuideOperation, on node: Backend.Node, _ facts: ScreenGuideElementFacts) -> AXError {
        switch operation {
        case .press: backend.perform(kAXPressAction, on: node)
        case .choose: backend.perform(facts.canPress ? kAXPressAction : kAXPickAction, on: node)
        case .focus: backend.focus(node)
        case .submit: backend.perform(kAXConfirmAction, on: node)
        case let .replaceText(text): backend.set(kAXValueAttribute, to: text, of: node)
        case let .insertText(text): backend.set(kAXSelectedTextAttribute, to: text, of: node)
        // Named by the control itself; the SDK has no constants for these.
        case .reveal: backend.perform("AXScrollToVisible", on: node)
        case let .page(up):
            // Not even tried where it is not offered: some apps then claim to have done it.
            facts.actions.contains(ScreenGuideElementFacts.pageAction(up: up))
                ? backend.perform(ScreenGuideElementFacts.pageAction(up: up), on: node) : .actionUnsupported
        // The pointer has its own way, and apps never come here.
        case .openApp, .quitApp, .click, .draw: .actionUnsupported
        }
    }

    /// An app that is slow to answer may still have done it, so only clear refusals count as failures.
    private static func mayHaveHappened(_ error: AXError) -> Bool {
        switch error {
        case .actionUnsupported, .attributeUnsupported, .illegalArgument, .invalidUIElement, .notImplemented, .apiDisabled, .noValue: false
        default: true
        }
    }

    /// The control offers the action and its app then does not know it.
    private static func isUnsupported(_ error: AXError) -> Bool {
        [.actionUnsupported, .attributeUnsupported, .notImplemented].contains(error)
    }

    /// Reads until something can be reported, for at most two seconds. A press that was answered and left the control
    /// alone, such as a calculator key, is given up on as soon as the readings settle: many never change their button.
    /// Everything else should become visible, and an app that did not answer may be slow to do it too.
    func check(
        _ operation: ScreenGuideOperation, answered: Bool, entry: Walker.Entry, before: ScreenGuideElementFacts,
        root: Walker.Root, walker: Walker, run: UUID
    ) async -> ScreenGuideStepOutcome {
        let isQuick = answered && (operation == .press || operation == .choose)
        let pauses = (isQuick ? Self.quickChecks : []) + Self.checks
        var previous: Reading?
        for attempt in 0...pauses.count {
            let onScreen = await windows(walker.pid)
            // A busy app that does not answer has not changed its window.
            var isSilent = false
            var windowChanged = false
            do { windowChanged = try walker.root(in: onScreen) != root } catch { isSilent = true }
            let after: ScreenGuideElementFacts?
            switch walker.facts(of: entry, in: root) {
            case let .found(facts, _): after = facts
            case .gone: after = nil
            // No answer says nothing.
            case .unanswered:
                after = before
                isSilent = true
            }
            let outcome = ScreenGuideActStepCheck.outcome(of: operation, before: before, after: after, windowChanged: windowChanged)
            if outcome != .unconfirmed { return outcome }
            // Two silences are not two equal readings.
            let reading = isSilent ? nil : Reading(windowChanged: windowChanged, after: after)
            if isQuick, attempt >= Self.quickChecks.count, let reading, reading == previous { break }
            previous = reading
            guard attempt < pauses.count, !isOver(run), (try? await clock.sleep(for: pauses[attempt])) != nil else { break }
        }
        return .unconfirmed
    }
}

extension ScreenGuideOperation {
    /// Never includes text or labels.
    var logName: String {
        switch self {
        case .press: "press"
        case .choose: "choose"
        case .focus: "focus"
        case .submit: "submit"
        case .replaceText: "replace"
        case .insertText: "insert"
        case .reveal: "reveal"
        case .page: "page"
        case .openApp: "open app"
        case .quitApp: "quit app"
        case .click: "click"
        case .draw: "draw"
        }
    }
}
