import ApplicationServices
import Extensions
import os
import ScreenGuide

/// What a pointer step needs beside Accessibility.
struct ScreenGuidePointerTools: Sendable {
    var pointing: any ScreenGuidePointing
    /// The process with the topmost window at each place, or nil where there is none.
    var owners: @Sendable ([CGPoint]) async -> [pid_t?]
    var displays: @Sendable () -> [CGRect]
}

/// Clicking and drawing. The pointer itself moves outside this actor, so the actor stays free for a new observation or
/// `stop` meanwhile; `gesture` keeps anything from acting beside it.
extension ScreenGuideActEngine {
    private enum Hit { case facts(ScreenGuideElementFacts?), silent }

    /// The app's panel needs a moment to let the mouse through.
    private static var panelChecks: Int { 10 }
    /// With the check before it and the rest of the pointer after it, about a second.
    private static var afterRefusal: Duration { .milliseconds(500) }
    private static var panelInterval: Duration { .milliseconds(20) }

    // MARK: What is there

    /// Only reads, so it may be asked while an earlier drawing of the same reply is under way. The one exception: before the
    /// first drawing of a reply, an open popover is dismissed.
    func pointerFacts(run: UUID, step: ScreenGuideStep, pid: pid_t) async throws -> [ScreenGuideElementFacts?] {
        let surroundings = await environment(pid)
        if isOver(run) { throw ScreenGuideActEnd.stopped }
        if let block = ScreenGuideActPolicy.block(in: surroundings) { throw ScreenGuideActEnd.blocked(block) }
        let starts = step.operation.pointerStarts
        // Out of date. Performing the step will say so.
        guard let observed, observed.run == run, observed.generation == step.generation, observed.pid == pid,
              let bounds = bounds(for: step, in: observed) else { return starts.map { _ in nil } }
        if case .draw = step.operation, step.index == 0, gesture == nil, observed.deed == .none,
           !ScreenGuideActPolicy.isBrowserOrUnknown(bundleID: surroundings.bundleID) {
            await closePopover(run: run, in: observed.root, pid: pid)
        }
        let facts = starts.map { start -> ScreenGuideElementFacts? in
            // Silence is no answer. It does not match what is found before acting, or is silence again, and nothing is done.
            guard !isOver(run), case let .facts(facts) = hit(place(start, in: observed, within: bounds), in: observed, for: step.operation)
            else { return nil }
            return facts
        }
        if isOver(run) { throw ScreenGuideActEnd.stopped }
        return facts
    }

    private func hit(_ place: CGPoint, in observed: Observed, for operation: ScreenGuideOperation) -> Hit {
        let node: Backend.Node
        switch backend.element(at: place, of: backend.application(observed.pid)) {
        case let .found(found): node = found
        case .nothing: return .facts(nil)
        case .unanswered: return .silent
        }
        guard let control = control(around: node) else { return .silent }
        let walker = Walker(backend: backend, pid: observed.pid)
        let dialog = observed.known.values.first { !$0.dialog.isEmpty }?.dialog ?? []
        let entry: Walker.Entry
        if let known = observed.known[control] { entry = known } else {
            guard let openers = walker.openers(around: control) else { return .silent }
            entry = Walker.Entry(node: control, dialog: dialog, openers: openers)
        }
        guard case var .found(facts, _) = walker.facts(
            of: entry, in: observed.root
        ) else { return .silent }
        if control != node, facts.name.isEmpty {
            guard case let .found(inner, _) = walker.facts(of: Walker.Entry(node: node), in: observed.root) else { return .silent }
            facts.labels = inner.labels
        }
        if case .draw = operation {
            guard let isInCollection = walker.isInCollection(node) else { return .silent }
            facts.isInCollection = isInCollection
        }
        return .facts(facts)
    }

    /// The text or picture inside a button is not what a click there means. Nil when the app does not answer.
    private func control(around node: Backend.Node) -> Backend.Node? {
        var current = node
        for _ in 0..<6 {
            switch backend.read([kAXRoleAttribute, kAXParentAttribute], of: current) {
            case .gone where current == node, .unanswered: return nil
            case .gone, .refused: return node
            case let .values(values):
                guard case let .text(role) = values[kAXRoleAttribute] else { return node }
                if Self.controls.contains(role) { return current }
                guard !Self.surroundings.contains(role), case let .node(parent) = values[kAXParentAttribute] else { return node }
                current = parent
            }
        }
        return node
    }

    private static var controls: Set<String> {
        [
            kAXButtonRole, "AXLink", kAXMenuButtonRole, kAXPopUpButtonRole, kAXMenuItemRole, kAXMenuBarItemRole, kAXCheckBoxRole,
            kAXRadioButtonRole, kAXDisclosureTriangleRole, kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, kAXSliderRole,
            kAXIncrementorRole, kAXScrollBarRole,
        ]
    }
    private static var surroundings: Set<String> { [kAXWindowRole, kAXSheetRole, kAXApplicationRole, "AXWebArea", kAXScrollAreaRole] }

    // MARK: Places

    /// The part of the window the pointer may use, or nil when a point of the step is not on any display.
    private func bounds(for step: ScreenGuideStep, in observed: Observed) -> CGRect? {
        let frame = observed.root.screenWindow.frame.insetBy(dx: 1, dy: 1)
        let points: [ScreenGuidePoint] = switch step.operation {
        case let .click(point, _): [point]
        case let .draw(strokes): strokes.flatMap(\.self)
        default: []
        }
        guard let pointer, !frame.isNull, !frame.isEmpty, !points.isEmpty,
              points.allSatisfy({ (0...1000).contains($0.x) && (0...1000).contains($0.y) }) else { return nil }
        let places = points.map { place($0, in: observed, within: frame) }
        let displays = pointer.displays().map { $0.insetBy(dx: 1, dy: 1) }
        // A curve between its points must not run off the display either.
        for display in displays where places.allSatisfy(display.contains) { return frame.intersection(display) }
        return places.allSatisfy { place in displays.contains { $0.contains(place) } } ? frame : nil
    }

    private func place(_ point: ScreenGuidePoint, in observed: Observed, within bounds: CGRect) -> CGPoint {
        ScreenGuidePointerPath.clamp(point.location(in: observed.root.screenWindow.frame), to: bounds)
    }

    // MARK: Performing

    /// One gesture at most, for each step of one observation at most once.
    func performPointer(run: UUID, step: ScreenGuideStep, pid: pid_t) async -> ScreenGuideStepResult {
        let deed: Observed.Deed = if case .draw = step.operation { .drawing } else { .click }
        guard gesture == nil, let observed, observed.run == run, observed.generation == step.generation, observed.pid == pid,
              observed.deed == .none || observed.deed == .drawing && deed == .drawing, !observed.pointerSteps.contains(step.index)
        else { return isOver(run) ? .skipped : .stale }
        // Taken before anything is waited for.
        self.observed?.deed = deed
        self.observed?.pointerSteps.insert(step.index)
        gesture = run
        var timings = ScreenGuideTimings()
        let performTime = screenGuideStopwatch(clock)
        let result = await use(run: run, step: step, observed: observed)
        timings.add(.perform, performTime())
        endGesture()
        let goesOn = if case let .performed(outcome) = result {
            ScreenGuideActBatch.continues(after: step.operation, outcome: outcome, wasAnswered: true)
        } else { false }
        if !goesOn, self.observed?.run == run, self.observed?.generation == step.generation { self.observed = nil }
        Logger.screenGuide.notice("Act step timings: \(timings.summary, privacy: .public)")
        Logger.screenGuide.notice("Act step: \(step.operation.logName, privacy: .public), \(result.logName, privacy: .public)")
        return result
    }

    // MARK: In place of a press

    /// Clicks a control whose app has just refused the press. Some apps refuse and press all the same, so this happens only
    /// if about a second later the title, the controls and the texts still are what they were when the window was read. The
    /// click passes every check of a pointer step, and what lies under the pointer must be this very control.
    func clickInstead(
        run: UUID, step: ScreenGuideStep, facts: ScreenGuideElementFacts, entry: Walker.Entry, observed: Observed
    ) async -> ScreenGuideStepResult {
        guard pointer != nil else { return .performed(.failed) }
        let walker = Walker(backend: backend, pid: observed.pid)
        let seen = await check(.press, answered: true, entry: entry, before: facts, root: observed.root, walker: walker, run: run)
        guard seen == .unconfirmed else { return .unanswered(seen) }
        // What the press did can show late.
        try? await clock.sleep(for: Self.afterRefusal)
        guard !isOver(run) else { return .performed(.failed) }
        let result = await click(run: run, step: step, facts: facts, entry: entry, observed: observed, onlyIfUnchanged: true)
        // It was not clicked, but the change may come from the press.
        return result == .stale ? .unanswered(.unconfirmed) : result
    }

    /// Clicks an item that its app marks as disabled, such as a photo in Photos, without pressing it first. The click passes
    /// every check of a pointer step, and what lies under the pointer must be this very item.
    func clickItem(
        run: UUID, step: ScreenGuideStep, facts: ScreenGuideElementFacts, entry: Walker.Entry, observed: Observed
    ) async -> ScreenGuideStepResult {
        guard pointer != nil else { return .performed(.failed) }
        let result = await click(run: run, step: step, facts: facts, entry: entry, observed: observed, onlyIfUnchanged: false)
        guard result == .stale, !isOver(run) else { return result }
        // Something else is there, for example a toolbar above the item. Looking again would find the same.
        let center = CGPoint(x: facts.frame.midX, y: facts.frame.midY)
        guard case let .facts(there) = hit(center, in: observed, for: .press), !Self.isSame(facts, there, for: .press) else { return .stale }
        return .performed(.failed)
    }

    /// Clicks the middle of a control.
    private func click(
        run: UUID, step: ScreenGuideStep, facts: ScreenGuideElementFacts, entry: Walker.Entry, observed: Observed, onlyIfUnchanged: Bool
    ) async -> ScreenGuideStepResult {
        let walker = Walker(backend: backend, pid: observed.pid)
        let window = observed.root.screenWindow.frame
        guard window.width > 0, window.height > 0, !facts.frame.isEmpty,
              gesture == nil, self.observed?.run == run, self.observed?.generation == step.generation else { return .performed(.failed) }
        let center = ScreenGuidePoint(
            x: Int(((facts.frame.midX - window.minX) / window.width * 1000).rounded()),
            y: Int(((facts.frame.midY - window.minY) / window.height * 1000).rounded())
        )
        var click = step
        click.operation = .click(center, count: 1)
        click.pointed = [facts]
        gesture = run
        let result = await use(run: run, step: click, observed: observed, onlyIfUnchanged: onlyIfUnchanged)
        endGesture()
        Logger.screenGuide.notice("Act step: click instead, \(result.logName, privacy: .public)")
        switch result {
        case .performed(.clicked):
            let seen = await check(.press, answered: true, entry: entry, before: facts, root: observed.root, walker: walker, run: run)
            return .performed([.gone, .windowChanged].contains(seen) ? seen : .clicked)
        default: return result
        }
    }

    private func isUnchanged(_ observed: Observed) -> Bool {
        let walker = Walker(backend: backend, pid: observed.pid)
        let now = walker.windowEntries(observed.root, includesMenus: observed.listsMenus, until: .now + Self.windowBudget)
        return !now.isPartial && !now.hasMoreTexts && walker.title(of: observed.root.window) == observed.title
            && now.entries.map { $0.1 } == observed.window
    }

    private func use(
        run: UUID, step: ScreenGuideStep, observed: Observed, onlyIfUnchanged: Bool = false
    ) async -> ScreenGuideStepResult {
        guard let pointer else { return .performed(.failed) }
        guard step.pointed.count == step.operation.pointerStarts.count else { return .stale }
        guard let bounds = bounds(for: step, in: observed) else { return .performed(.failed) }
        let starts = step.operation.pointerStarts.map { place($0, in: observed, within: bounds) }
        let ends = step.operation.pointerEnds.map { place($0, in: observed, within: bounds) }
        let mouse = ScreenGuidePointer(pointing: pointer.pointing, clock: clock)
        let mayGoOn: @Sendable () -> Bool = { [weak self] in self.map { !$0.isOver(run) } ?? false }
        guard await mouse.rests(mayGoOn: mayGoOn) else { return isOver(run) ? .skipped : .userTookOver }
        for _ in 0..<Self.panelChecks where !isOver(run) {
            guard await pointer.owners(starts).contains(getpid()) else { break }
            try? await clock.sleep(for: Self.panelInterval)
        }
        if onlyIfUnchanged, !isUnchanged(observed) { return isOver(run) ? .skipped : .stale }
        // Every place first, so that a drawing is not begun that cannot be finished.
        // An earlier drawing of this reply has changed the canvas, so then the places are judged but not compared.
        let isFirst = observed.deed == .none
        if let refusal = await refusal(run, step, at: starts, endingAt: ends, shown: isFirst ? step.pointed : nil, observed) {
            return refusal
        }
        guard var hand = mouse.begin() else { return .userTookOver }
        var strokes: [[CGPoint]] = []
        var clicks = 0
        switch step.operation {
        case let .click(_, count): clicks = count
        case let .draw(points):
            strokes = ScreenGuidePointerPath.paths(
                points.map { $0.map { place($0, in: observed, within: bounds) } }, within: bounds
            )
        default: return .performed(.failed)
        }
        for (index, start) in starts.enumerated() {
            if index > 0 { try? await clock.sleep(for: ScreenGuidePointer.pause) }
            var result = await mouse.reach(start, &hand, mayGoOn: mayGoOn)
            if result == .finished {
                // The first stroke changes the canvas, so what lies under the later ones is judged but not compared.
                let shown = index == 0 && isFirst ? [step.pointed[0]] : nil
                let ending = ends.isEmpty ? [] : [ends[index]]
                if let refusal = await refusal(run, step, at: [start], endingAt: ending, shown: shown, observed) {
                    if !isOver(run) { _ = await mouse.finish(&hand, mayGoOn: mayGoOn) }
                    return hand.hasPressed ? .performed(.unconfirmed) : refusal
                }
                result = clicks > 0 ? await mouse.click(start, count: clicks, &hand, mayGoOn: mayGoOn)
                    : await mouse.draw(strokes[index], &hand, mayGoOn: mayGoOn)
            }
            if let end = Self.end(result, hand) { return end }
        }
        if await mouse.finish(&hand, mayGoOn: mayGoOn) == .userMoved { return .userTookOver }
        return .performed(clicks > 0 ? .clicked : .drawn)
    }

    /// Nil when the gesture may go on. What was begun and not completed counts as uncertain.
    private static func end(_ result: ScreenGuidePointerResult, _ hand: ScreenGuidePointer.Hand) -> ScreenGuideStepResult? {
        switch result {
        case .finished: nil
        case .userMoved: .userTookOver
        case .stopped: hand.hasPressed ? .performed(.unconfirmed) : .skipped
        case .failed: .performed(hand.hasPressed ? .unconfirmed : .failed)
        }
    }

    /// Everything that must hold right before the pointer goes down at these places. Nil when it does.
    private func refusal(
        _ run: UUID, _ step: ScreenGuideStep, at places: [CGPoint], endingAt ends: [CGPoint],
        shown: [ScreenGuideElementFacts?]?, _ observed: Observed
    ) async -> ScreenGuideStepResult? {
        guard let pointer else { return .performed(.failed) }
        let onScreen = await windows(observed.pid)
        let owners = await pointer.owners(places + ends)
        let surroundings = await environment(observed.pid)
        // Nothing from here to the return can wait.
        guard !isOver(run) else { return .skipped }
        if let block = ScreenGuideActPolicy.block(in: surroundings) { return .refused(block) }
        var step = step
        step.mayDelete = step.mayDelete && !ScreenGuideActPolicy.isBrowserOrUnknown(bundleID: surroundings.bundleID)
        let root = try? Walker(backend: backend, pid: observed.pid).root(in: onScreen)
        guard let root, root == observed.root, root.screenWindow == observed.root.screenWindow else { return .stale }
        guard owners.count == places.count + ends.count, owners.allSatisfy({ $0 == observed.pid }) else { return .performed(.failed) }
        for (index, place) in places.enumerated() {
            guard !isOver(run) else { return .skipped }
            guard case let .facts(facts) = hit(place, in: observed, for: step.operation) else { return .stale }
            if let shown, !Self.isSame(shown[index], facts, for: step.operation) {
                // A click on Confirm closed the menu, and looking again would only repeat that.
                return shown[index]?.openers.isEmpty == false && facts?.openers.isEmpty != false ? .handOver(.opensMenu) : .stale
            }
            switch ScreenGuideActPolicy.pointerVerdict(for: step, on: facts, targetPID: observed.pid) {
            case let .allow(warnings): guard step.hasConfirmed(warnings) else { return .stale }
            case let .handOver(reason): return .handOver(reason)
            case let .block(block): return .refused(block)
            }
        }
        for place in ends {
            guard !isOver(run) else { return .skipped }
            guard case let .facts(facts) = hit(place, in: observed, for: step.operation) else { return .stale }
            guard ScreenGuideActPolicy.mayEndStroke(on: facts, targetPID: observed.pid) else { return .refused(.notCanvas) }
        }
        return isOver(run) ? .skipped : nil
    }

    private static func isSame(
        _ shown: ScreenGuideElementFacts?, _ live: ScreenGuideElementFacts?, for operation: ScreenGuideOperation
    ) -> Bool {
        guard let shown, let live else { return shown == nil && live == nil }
        return ScreenGuideActStepCheck.isUnchanged(shown, live, for: operation)
    }

    // MARK: One at a time

    /// A new observation would let new steps begin. After a stop the pointer is released within a few milliseconds.
    func waitForGesture() async throws {
        while let gesture {
            guard isStopped(gesture) else { throw ScreenGuideActEnd.stopped }
            await withCheckedContinuation { gestureWaiters.append($0) }
        }
    }

    private func endGesture() {
        gesture = nil
        let waiting = gestureWaiters
        gestureWaiters = []
        for waiter in waiting { waiter.resume() }
    }
}

private extension ScreenGuideStepResult {
    /// Fixed words only.
    var logName: String {
        switch self {
        case let .performed(outcome), let .unanswered(outcome), let .switched(outcome, _): outcome.rawValue
        case .stale: "stale"
        case let .refused(block): "refused \(block.rawValue)"
        case let .handOver(reason): "handed over \(reason.rawValue)"
        case .skipped: "skipped"
        case .userTookOver: "user took over"
        }
    }
}
