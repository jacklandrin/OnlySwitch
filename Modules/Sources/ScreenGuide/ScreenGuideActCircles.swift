import Foundation

/// Notices a run that goes round and round: the same step where the window looks the same, with other steps in between.
/// Undoing several times in a row is no circle; what repeats without a change is judged elsewhere.
struct ScreenGuideActCircles: Equatable, Sendable {
    private struct Entry: Equatable, Sendable {
        var step: ScreenGuideStep
        var observation: ScreenGuideObservation
    }

    /// The step in hand is this repetition of the same step. The model is told from the first one on.
    static let maximumRepetitions = 3
    /// What a click did may not show in the list of controls, so five squares may be added the same way.
    static let maximumRepetitionsWithClicks = 5

    private var entries: [Entry] = []
    /// Whether the latest step was such a repetition.
    private(set) var isRepeating = false

    /// Whether the run should end instead of taking this step.
    mutating func isStuck(taking step: ScreenGuideStep, in observation: ScreenGuideObservation) -> Bool {
        switch step.operation {
        case .press, .choose, .submit, .click: break
        // Something gets done.
        case .replaceText, .insertText, .openApp, .quitApp:
            self = Self()
            return false
        // Whether something gets drawn shows only afterwards.
        case .draw, .focus, .reveal, .page:
            note(step, in: observation)
            return false
        }
        var repetitions = 0
        var hasOther = false
        for entry in entries.reversed() {
            if !Self.isSame(entry.step, step) {
                hasOther = true
            } else if hasOther, entry.observation.looksLike(observation) {
                repetitions += 1
                hasOther = false
            }
        }
        note(step, in: observation)
        isRepeating = repetitions > 0
        let hasClicks = entries.contains { if case .click = $0.step.operation { true } else { false } }
        return repetitions >= (hasClicks ? Self.maximumRepetitionsWithClicks : Self.maximumRepetitions)
    }

    /// A step that is no repetition by itself but lies between others.
    mutating func note(_ step: ScreenGuideStep, in observation: ScreenGuideObservation) {
        isRepeating = false
        entries.append(Entry(step: step, observation: observation))
    }

    /// A model never clicks twice at exactly the same place.
    private static func isSame(_ one: ScreenGuideStep, _ other: ScreenGuideStep) -> Bool {
        if case let .click(first, _) = one.operation, case let .click(second, _) = other.operation {
            return abs(first.x - second.x) <= 30 && abs(first.y - second.y) <= 30
        }
        return one.operation == other.operation && !one.operation.isPointer && one.facts.name == other.facts.name
            && one.facts.path == other.facts.path && one.facts.role == other.facts.role
    }
}
