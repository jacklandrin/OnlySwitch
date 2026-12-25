import ApplicationServices
import ScreenGuide

/// A click on Confirm closes a menu or popover of the other app. The item is still what the user confirmed, so what it was in is
/// opened once more.
extension ScreenGuideActEngine {
    enum Reopening {
        /// It is in no menu, or in one that is still open, or everything has to be looked at anew.
        case notNeeded
        case found(Walker.Entry)
        /// Only the user can get there again.
        case impossible
    }

    private static var openingChecks: Int { 15 }
    private static var openingInterval: Duration { .milliseconds(100) }

    func reopened(_ entry: Walker.Entry, for step: ScreenGuideStep, run: UUID, in observed: Observed, walker: Walker) async -> Reopening {
        guard [.press, .choose].contains(step.operation), let opener = entry.openers.last, case .some(nil) = opened(by: opener) else { return .notNeeded }
        // A menu within a menu.
        guard entry.openers.count == 1, let known = observed.known[opener] else { return .impossible }
        let onScreen = await windows(observed.pid)
        let surroundings = await environment(observed.pid)
        // Nothing from here to the press can wait.
        guard !isOver(run), ScreenGuideActPolicy.block(in: surroundings) == nil, (try? walker.root(in: onScreen)) == observed.root,
              case let .found(facts, _) = walker.facts(of: known, in: observed.root), let name = try? walker.openerName(of: opener),
              step.facts.openers == [name] else { return .notNeeded }
        // It was seen to open something, so having no name is all that may be said against it.
        guard facts.canPress, case let .allow(warnings) = ScreenGuideActPolicy.verdict(for: .press, on: facts, targetPID: observed.pid),
              warnings.allSatisfy({ !$0.isSerious || $0 == .unnamed }) else { return .impossible }
        guard !isOver(run) else { return .notNeeded }
        _ = backend.perform(kAXPressAction, on: opener)
        for _ in 0..<Self.openingChecks {
            guard !isOver(run) else { return .notNeeded }
            if case let .some(.some(container)) = opened(by: opener) {
                let start = Walker.Entry(node: container, path: known.path, dialog: entry.dialog, openers: entry.openers)
                if let item = find(step, from: start, in: observed, walker: walker) { return .found(item) }
            }
            guard (try? await clock.sleep(for: Self.openingInterval)) != nil else { return .notNeeded }
        }
        return .impossible
    }

    /// The menu or popover of a control, or nil inside when it is closed. Nil when the app does not answer.
    private func opened(by opener: Backend.Node) -> Backend.Node?? {
        guard case let .values(values) = backend.read([kAXChildrenAttribute], of: opener) else { return nil }
        guard case let .nodes(children) = values[kAXChildrenAttribute] else { return .some(nil) }
        for child in children {
            guard case let .values(values) = backend.read([kAXRoleAttribute], of: child) else { return nil }
            if case let .text(role) = values[kAXRoleAttribute], Walker.opened.contains(role) { return child }
        }
        return .some(nil)
    }

    /// Exactly one item must be equal to what was confirmed.
    private func find(_ step: ScreenGuideStep, from start: Walker.Entry, in observed: Observed, walker: Walker) -> Walker.Entry? {
        var queue = [start]
        var found: [Walker.Entry] = []
        var next = 0
        while next < queue.count, next < 300 {
            let entry = queue[next]
            next += 1
            guard case let .found(facts, values) = walker.facts(of: entry, in: observed.root), !facts.isSecure else { continue }
            if ScreenGuideActStepCheck.isUnchanged(step.facts, facts, for: step.operation) { found.append(entry) }
            guard case let .nodes(children) = values[kAXChildrenAttribute] else { continue }
            let path = walker.path(in: entry, facts)
            queue += children.map { Walker.Entry(node: $0, path: path, dialog: entry.dialog, openers: entry.openers) }
        }
        return found.count == 1 ? found[0] : nil
    }
}
