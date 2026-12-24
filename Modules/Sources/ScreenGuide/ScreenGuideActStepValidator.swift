import Foundation

enum ScreenGuideStepDecision: Equatable, Sendable {
    /// Scrolling only.
    case automatic(ScreenGuideStep)
    case confirm(ScreenGuideStep, [ScreenGuideActWarning])
    case handOver(ScreenGuideStep, ScreenGuideHandOver)
    case end(ScreenGuideActEnd)
}

/// Turns a model step into one that code understands, or ends the run. Never picks a different element.
enum ScreenGuideActStepValidator {
    static func decide(
        _ proposal: ScreenGuideModelStep, in observation: ScreenGuideObservation, generation: Int, index: Int = 0, targetPID: Int32
    ) -> ScreenGuideStepDecision {
        let id: Int
        switch proposal.kind {
        case .done: return .end(.done(proposal.reason))
        case .cannot: return .end(.cannot(proposal.reason))
        case let .press(element), let .setText(element, _, _), let .chooseMenu(element), let .scroll(element, _): id = element
        }
        let found = observation.elements.filter { $0.id == id }
        guard found.count == 1 else { return .end(.badStep) }
        let facts = found[0].facts
        guard let operation = operation(for: proposal.kind, on: facts) else { return .end(.unavailableStep) }
        let step = ScreenGuideStep(generation: generation, index: index, elementID: id, operation: operation, facts: facts)
        switch ScreenGuideActPolicy.verdict(for: operation, on: facts, targetPID: targetPID) {
        case let .block(block): return .end(.blocked(block))
        case let .handOver(reason): return .handOver(step, reason)
        case let .allow(warnings):
            if operation.isScrolling { return .automatic(step) }
            return proposal.isRisky ? .handOver(step, .risky) : .confirm(step, warnings)
        }
    }

    /// Nil when the control does not offer what was asked for.
    private static func operation(for kind: ScreenGuideModelStep.Kind, on facts: ScreenGuideElementFacts) -> ScreenGuideOperation? {
        switch kind {
        case .press:
            if facts.isMenuItem { return nil }
            if facts.isText { return facts.isFocusSettable ? .focus : nil }
            return facts.canPress ? .press : nil
        case .chooseMenu:
            return facts.isMenuItem && (facts.canPress || facts.actions.contains("AXPick")) ? .choose : nil
        case let .setText(_, text, inserts):
            guard facts.isText, facts.isValueSettable else { return nil }
            return inserts ? .insertText(text) : .replaceText(text)
        case let .scroll(_, isUp):
            guard let isUp else { return facts.actions.contains("AXScrollToVisible") ? .reveal : nil }
            return facts.actions.contains(isUp ? "AXScrollUpByPage" : "AXScrollDownByPage") ? .page(up: isUp) : nil
        case .done, .cannot: return nil
        }
    }
}
