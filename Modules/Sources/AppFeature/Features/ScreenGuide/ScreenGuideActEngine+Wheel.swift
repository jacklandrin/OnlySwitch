import ApplicationServices
import Extensions
import os
import ScreenGuide

/// Scrolling with the wheel, for controls that offer to scroll and whose app then refuses, and for web pages, which do not
/// offer it. The user decided on it. Nothing is pressed, so what lies under the pointer matters only where the wheel would
/// change a value.
extension ScreenGuideActEngine {
    /// Some of the old contents stays visible.
    private static var pagePart: CGFloat { 0.8 }
    private static var smallestSide: CGFloat { 20 }
    private static var movedChecks: [Duration] { [.milliseconds(100), .milliseconds(200), .milliseconds(400), .milliseconds(600), .milliseconds(700)] }
    /// Parts of the area, the middle first.
    private static var spots: [CGPoint] {
        [(0.5, 0.5), (0.5, 0.3), (0.5, 0.7), (0.25, 0.5), (0.75, 0.5), (0.5, 0.12), (0.5, 0.88)].map { CGPoint(x: $0.0, y: $0.1) }
    }
    /// The wheel can change these.
    private static var takesWheel: Set<String> {
        [
            kAXSliderRole, kAXIncrementorRole, kAXPopUpButtonRole, kAXComboBoxRole, kAXTextFieldRole, kAXScrollBarRole, "AXDateField",
            "AXDateTimeArea", "AXTimeField", kAXMenuRole, kAXMenuItemRole,
        ]
    }

    func scrollInstead(
        run: UUID, step: ScreenGuideStep, facts: ScreenGuideElementFacts, entry: Walker.Entry, observed: Observed
    ) async -> ScreenGuideStepResult {
        guard let pointer, gesture == nil, self.observed?.run == run, self.observed?.generation == step.generation else { return .performed(.failed) }
        let window = observed.root.screenWindow.frame.insetBy(dx: 1, dy: 1)
        guard let turn = Self.turn(step.operation, facts.frame, in: window) else { return .performed(.notMoved) }
        // A long document reaches far beyond the window, and the window can reach beyond the display.
        let part = pointer.displays().map { $0.insetBy(dx: 1, dy: 1).intersection(turn.area) }.filter { !$0.isNull }
            .max { $0.width * $0.height < $1.width * $1.height }
        guard let part, part.width >= Self.smallestSide, part.height >= Self.smallestSide else { return .performed(.failed) }
        gesture = run
        let result = await turnWheel(
            run: run, by: turn.distance ?? (turn.isUp ? 1 : -1) * part.height * Self.pagePart, in: part,
            node: entry.node, isContainer: step.operation != .reveal, observed: observed, pointer: pointer
        )
        endGesture()
        Logger.screenGuide.notice("Act step: wheel instead, \(result.logName, privacy: .public)")
        return result
    }

    private static func turn(
        _ operation: ScreenGuideOperation, _ frame: CGRect, in window: CGRect
    ) -> (area: CGRect, isUp: Bool, distance: CGFloat?)? {
        switch operation {
        case let .page(up): return (frame.intersection(window), up, nil)
        case .reveal:
            // Only what is above or below the window, and at most a page at a time.
            guard !frame.isEmpty, !window.isEmpty, frame.maxX > window.minX, frame.minX < window.maxX, !(window.minY...window.maxY).contains(frame.midY) else { return nil }
            let limit = window.height * pagePart
            // What it is in is most likely above or below it.
            let column = CGRect(x: frame.minX, y: window.minY, width: max(frame.width, smallestSide), height: window.height)
            return (column.intersection(window), frame.midY < window.midY, max(-limit, min(limit, window.midY - frame.midY)))
        default: return nil
        }
    }

    private func turnWheel(
        run: UUID, by distance: CGFloat, in area: CGRect, node: Backend.Node, isContainer: Bool, observed: Observed, pointer: ScreenGuidePointerTools
    ) async -> ScreenGuideStepResult {
        let mouse = ScreenGuidePointer(pointing: pointer.pointing, clock: clock)
        let mayGoOn: @Sendable () -> Bool = { [weak self] in self.map { !$0.isOver(run) } ?? false }
        guard await mouse.rests(mayGoOn: mayGoOn) else { return isOver(run) ? .skipped : .userTookOver }
        let places = Self.spots.map { CGPoint(x: (area.minX + area.width * $0.x).rounded(), y: (area.minY + area.height * $0.y).rounded()) }
        for _ in 0..<Self.panelChecks where !isOver(run) {
            guard await pointer.owners(places).contains(getpid()) else { break }
            try? await clock.sleep(for: Self.panelInterval)
        }
        let owners = await pointer.owners(places)
        guard !isOver(run) else { return .skipped }
        let container = isContainer ? node : nil
        let usable = zip(places, owners).filter { $0.1 == observed.pid }.map { (place: $0.0, target: target(at: $0.0, inside: container, observed)) }
        // A list inside the area would take the wheel.
        guard let place = (usable.first { $0.target == .itself } ?? usable.first { $0.target == .inner })?.place else { return .performed(.failed) }
        let before = marks(observed, node)
        if let refusal = await wheelRefusal(run, at: place, inside: container, observed) { return refusal }
        guard var hand = mouse.begin() else { return .userTookOver }
        var result = await mouse.reach(place, &hand, mayGoOn: mayGoOn)
        if result == .finished {
            if let refusal = await wheelRefusal(run, at: place, inside: container, observed) {
                if !isOver(run) { _ = await mouse.finish(&hand, mayGoOn: mayGoOn) }
                return refusal
            }
            var left = Int32(distance.rounded())
            // The contents that come under the pointer must not be a value either.
            while left != 0, result == .finished, !hand.hasPressed || target(at: place, inside: container, observed) != nil {
                let part = max(-ScreenGuidePointer.wheelStep, min(ScreenGuidePointer.wheelStep, left))
                result = await mouse.turn(place, by: part, &hand, mayGoOn: mayGoOn)
                left -= part
            }
        }
        if let end = Self.end(result, hand) { return end }
        if await mouse.finish(&hand, mayGoOn: mayGoOn) == .userMoved { return .userTookOver }
        // At the end of a list the contents can give way and spring back, so one look is not enough.
        var seen = Movement.none
        var last = before
        for pause in Self.movedChecks {
            guard !isOver(run), (try? await clock.sleep(for: pause)) != nil else { return .performed(.unconfirmed) }
            let now = marks(observed, node)
            seen = Self.movement(from: before, to: now, in: area, isUp: distance > 0, of: isContainer ? nil : node)
            if seen == .scrolled, now == last { return .performed(.scrolled) }
            last = now
        }
        return .performed(seen == .none ? .notMoved : seen == .scrolled ? .scrolled : .unconfirmed)
    }

    /// Everything that must hold right before the wheel turns. Nil when it does.
    private func wheelRefusal(_ run: UUID, at place: CGPoint, inside container: Backend.Node?, _ observed: Observed) async -> ScreenGuideStepResult? {
        guard let pointer else { return .performed(.failed) }
        let onScreen = await windows(observed.pid)
        let owners = await pointer.owners([place])
        let surroundings = await environment(observed.pid)
        // Nothing from here to the return can wait.
        guard !isOver(run) else { return .skipped }
        if let block = ScreenGuideActPolicy.block(in: surroundings) { return .refused(block) }
        let root = try? Walker(backend: backend, pid: observed.pid).root(in: onScreen)
        guard let root, root == observed.root, root.screenWindow == observed.root.screenWindow else { return .stale }
        guard owners == [observed.pid], target(at: place, inside: container, observed) != nil else { return .performed(.failed) }
        return isOver(run) ? .skipped : nil
    }

    private enum Target { case itself, inner }

    /// What the wheel would scroll there: the container itself, or something in it that can scroll as well. Nil outside the
    /// container and where it could change a value.
    private func target(at place: CGPoint, inside container: Backend.Node?, _ observed: Observed) -> Target? {
        guard case let .found(node) = backend.element(at: place, of: backend.application(observed.pid)),
              let around = Walker(backend: backend, pid: observed.pid).around(node), backend.pid(of: node) == observed.pid else { return nil }
        guard let end = container == nil ? around.count : around.firstIndex(where: { $0.node == container }) else { return nil }
        let inner = around[..<end]
        guard !inner.contains(where: { Self.takesWheel.contains($0.role) }) else { return nil }
        guard container != nil else { return .itself }
        return inner.contains {
            [kAXTextAreaRole, kAXScrollAreaRole].contains($0.role)
                || backend.actions(of: $0.node)?.isDisjoint(with: ["AXScrollUpByPage", "AXScrollDownByPage"]) != true
        } ? .inner : .itself
    }

    // MARK: Whether it moved

    private struct Mark: Equatable { var frame: CGRect, text: [String] }
    private enum Movement { case none, unclear, scrolled }
    private static var leastShift: CGFloat { 2 }

    private func marks(_ observed: Observed, _ node: Backend.Node) -> [Backend.Node: Mark] {
        let walker = Walker(backend: backend, pid: observed.pid)
        let entries = walker.windowEntries(observed.root, includesMenus: observed.listsMenus, until: .now + Self.windowBudget).entries
        var result = Dictionary(entries.map { ($0.0.node, Mark(frame: $0.1.frame, text: $0.1.labels + [$0.1.value ?? ""])) }, uniquingKeysWith: { first, _ in first })
        // It may not be listed, where there is too much.
        if result[node] == nil, let entry = observed.known[node], case let .found(facts, _) = walker.facts(of: entry, in: observed.root) {
            result[node] = Mark(frame: facts.frame, text: [])
        }
        return result
    }

    /// Scrolled is only what went the way of the wheel, or an area with mostly other contents, because some lists reuse their
    /// rows. A button that shows under the pointer or a clock is no scrolling. With `node`, only that counts.
    private static func movement(
        from before: [Backend.Node: Mark], to after: [Backend.Node: Mark], in area: CGRect, isUp: Bool, of node: Backend.Node?
    ) -> Movement {
        func hasShifted(_ node: Backend.Node) -> Bool {
            guard let old = before[node], let new = after[node], old.frame.size == new.frame.size else { return false }
            let shift = new.frame.minY - old.frame.minY
            return isUp ? shift >= leastShift : shift <= -leastShift
        }
        let isSame = before.count == after.count && before.allSatisfy { after[$0.key]?.frame == $0.value.frame }
        if let node { return hasShifted(node) ? .scrolled : isSame ? .none : .unclear }
        let inside = before.filter { $0.value.frame.intersects(area) && !$0.value.frame.contains(area) }
        if inside.keys.contains(where: hasShifted) { return .scrolled }
        let others = inside.count { after[$0.key] != $0.value }
        if inside.count >= 4, others * 2 > inside.count { return .scrolled }
        return isSame ? .none : .unclear
    }
}
