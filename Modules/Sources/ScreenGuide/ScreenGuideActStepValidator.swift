import CoreGraphics
import Foundation

enum ScreenGuideStepDecision: Equatable, Sendable {
    /// Scrolling only.
    case automatic(ScreenGuideStep)
    case confirm(ScreenGuideStep, [ScreenGuideActWarning])
    case handOver(ScreenGuideStep, ScreenGuideHandOver)
    /// Nothing is done. The step is recorded as failed, and the window is looked at again.
    case fail(ScreenGuideStep)
    case end(ScreenGuideActEnd)
}

/// Turns a model step into one that code understands, or ends the run. Never picks a different element.
enum ScreenGuideActStepValidator {
    static func decide(
        _ proposal: ScreenGuideModelStep, in observation: ScreenGuideObservation, generation: Int, index: Int = 0, targetPID: Int32,
        mayDelete: Bool = false
    ) -> ScreenGuideStepDecision {
        let id: Int
        switch proposal.kind {
        case .done: return .end(.done(proposal.reason))
        case .cannot: return .end(.cannot(proposal.reason))
        case let .delegate(draft): return .end(.delegated(draft))
        case let .openApp(name), let .quitApp(name):
            let operation: ScreenGuideOperation = if case .openApp = proposal.kind { .openApp(name) } else { .quitApp(name) }
            var facts = ScreenGuideElementFacts(pid: targetPID, role: "", frame: .zero)
            facts.labels = [name]
            let step = ScreenGuideStep(generation: generation, index: index, elementID: 0, operation: operation, facts: facts)
            return .confirm(step, doubted([], isRisky: proposal.isRisky))
        case let .click(point, count, label):
            var facts = ScreenGuideElementFacts(pid: targetPID, role: "", frame: .zero)
            facts.labels = label.isEmpty ? [] : [label]
            return pointerStep(
                .click(point, count: count), through: [point], facts, inset: -12, in: observation, generation: generation, index: index,
                mayDelete: mayDelete
            )
        case let .draw(strokes):
            return pointerStep(
                .draw(strokes), through: strokes.flatMap { $0 }, ScreenGuideElementFacts(pid: targetPID, role: "", frame: .zero),
                inset: -10, in: observation, generation: generation, index: index, mayDelete: mayDelete
            )
        case let .press(element), let .submit(element), let .setText(element, _, _), let .chooseMenu(element), let .scroll(element, _): id = element
        }
        let found = observation.elements.filter { $0.id == id }
        guard found.count == 1, !ScreenGuideActPolicy.isWindowPart(found[0].facts) else { return .end(.badStep) }
        let facts = found[0].facts
        guard let operation = operation(for: proposal.kind, on: facts) else { return .end(.unavailableStep) }
        var step = ScreenGuideStep(generation: generation, index: index, elementID: id, operation: operation, facts: facts)
        step.mayDelete = mayDelete
        // A page that is in view already would only claim to have been revealed. The model has to say which way it goes.
        if operation == .reveal, facts.isPage, facts.frame.intersects(observation.windowFrame) { return .fail(step) }
        switch ScreenGuideActPolicy.verdict(for: operation, on: facts, targetPID: targetPID, mayDelete: mayDelete) {
        // The model may find another way.
        case .block(.disabled): return .fail(step)
        case let .block(block): return .end(.blocked(block))
        case let .handOver(reason): return .handOver(step, reason)
        case let .allow(warnings):
            if operation.isScrolling { return .automatic(step) }
            if operation == .press, ScreenGuideActPolicy.leavesMenu(facts, bundleID: observation.bundleID) { return .handOver(step, .opensMenu) }
            return .confirm(step, doubted(warnings, isRisky: proposal.isRisky))
        }
    }

    /// Without what lies under the pointer, which the second half judges. `facts` get the rectangle the step covers.
    private static func pointerStep(
        _ operation: ScreenGuideOperation, through points: [ScreenGuidePoint], _ facts: ScreenGuideElementFacts, inset: CGFloat,
        in observation: ScreenGuideObservation, generation: Int, index: Int, mayDelete: Bool
    ) -> ScreenGuideStepDecision {
        guard observation.hasApp else { return .end(.badStep) }
        let places = points.map { $0.location(in: observation.windowFrame) }
        let xs = places.map(\.x), ys = places.map(\.y)
        var facts = facts
        facts.frame = CGRect(
            x: xs.min() ?? 0, y: ys.min() ?? 0,
            width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0)
        ).insetBy(dx: inset, dy: inset)
        var step = ScreenGuideStep(generation: generation, index: index, elementID: 0, operation: operation, facts: facts)
        step.mayDelete = mayDelete
        return .confirm(step, [])
    }

    /// Nil when the control does not offer what was asked for.
    private static func operation(for kind: ScreenGuideModelStep.Kind, on facts: ScreenGuideElementFacts) -> ScreenGuideOperation? {
        switch kind {
        case .press:
            if facts.isMenuItem { return nil }
            if facts.isText { return facts.isFocusSettable ? .focus : nil }
            return facts.canPress ? .press : nil
        case .submit: return facts.canSubmit ? .submit : nil
        case .chooseMenu:
            return facts.isMenuItem && (facts.canPress || facts.actions.contains("AXPick")) ? .choose : nil
        case let .setText(_, text, inserts):
            guard facts.isText, facts.isValueSettable else { return nil }
            return inserts ? .insertText(text) : .replaceText(text)
        case let .scroll(_, isUp):
            guard let isUp else { return facts.actions.contains("AXScrollToVisible") ? .reveal : nil }
            return facts.canPage(up: isUp) ? .page(up: isUp) : nil
        case .done, .cannot, .delegate, .openApp, .quitApp, .click, .draw: return nil
        }
    }
}
