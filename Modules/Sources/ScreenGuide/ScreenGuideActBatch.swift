/// The rules for running several steps of one reply.
public enum ScreenGuideActBatch {
    /// Whether the next step of the same reply may follow. After anything else the window is looked at again.
    public static func continues(
        after operation: ScreenGuideOperation, outcome: ScreenGuideStepOutcome, wasAnswered: Bool
    ) -> Bool {
        // It loads or closes something, whatever the field looks like.
        guard wasAnswered, operation != .submit else { return false }
        return switch outcome {
        case .textMatches, .focused, .changed: true
        // The next stroke set of the same figure.
        case .drawn: if case .draw = operation { true } else { false }
        // A calculator's key never changes itself.
        case .unconfirmed: operation == .press
        case .gone, .windowChanged, .scrolled, .failed, .leftToUser, .notDone: false
        case .appOpened, .appQuit, .noSuchApp, .deniedApp, .clicked, .notCanvas, .notMoved: false
        }
    }

    /// Whether this step may follow that one without a new look. What a press leads to can arrive late, for example another
    /// message after "Next", and "Archive" would look unchanged until then. So a press is followed only by another key of
    /// the same number pad, or by another checkbox after a checkbox.
    static func mayFollow(
        _ next: ScreenGuideStep, after last: ScreenGuideStep, in observation: ScreenGuideObservation
    ) -> Bool {
        // A pointer step was chosen in a picture, so only more drawing follows drawing.
        if next.operation.isPointer || last.operation.isPointer {
            guard case .draw = last.operation, case .draw = next.operation else { return false }
            return true
        }
        guard [.press, .choose, .submit].contains(last.operation) else { return true }
        guard last.operation == .press, next.operation == .press, next.facts.role == last.facts.role,
              next.facts.path == last.facts.path else { return false }
        return switch last.facts.role {
        case "AXCheckBox": true
        case "AXButton": hasNumberPad(at: last.facts.path, in: observation)
        default: false
        }
    }

    /// The "=" of a calculator often is the button for Return as well. It does no more than its name says.
    static func isEqualsKey(_ step: ScreenGuideStep, in observation: ScreenGuideObservation) -> Bool {
        step.operation == .press && step.facts.role == "AXButton"
            && ([step.facts.identifier] + step.facts.labels).contains { ["=", "equals"].contains($0.lowercased()) }
            && hasNumberPad(at: step.facts.path, in: observation)
    }

    /// How many looks without a change end a run. A place that cannot be scrolled is told to the model, which then may try another one.
    static func maximumUnchanged(after records: [ScreenGuideActRecord]) -> Int {
        records.last.map { $0.step.operation.isScrolling && [.failed, .notMoved].contains($0.outcome) } == true ? 3 : 2
    }

    /// The scrolling that has just failed for this control, with nothing else done since.
    static func failedScrolling(of facts: ScreenGuideElementFacts, in records: [ScreenGuideActRecord]) -> [ScreenGuideOperation] {
        records.reversed().prefix { [.failed, .notMoved, .notDone].contains($0.outcome) }.filter { record in
            let other = record.step.facts
            return record.step.operation.isScrolling && [.failed, .notMoved].contains(record.outcome) && other.role == facts.role
                && other.name == facts.name && other.path == facts.path && other.frame == facts.frame
        }.map(\.step.operation)
    }

    /// Whether the last three attempts were this very use of the pointer, also in place of a press, or drawings that could not begin.
    static func goesInCircles(_ step: ScreenGuideStep, after records: [ScreenGuideActRecord]) -> Bool {
        // A disabled control does not get better.
        if step.isOnDisabled, records.suffix(2).count(where: { $0.outcome == .failed && $0.step.isSameRequest(as: step) }) == 2 { return true }
        let last = records.suffix(3)
        let isClicked = step.operation == .press && last.allSatisfy { $0.outcome == .clicked }
        guard step.operation.isPointer || isClicked, last.count == 3 else { return false }
        return last.allSatisfy { $0.step.isSameRequest(as: step) } || last.allSatisfy { $0.outcome == .notCanvas }
    }

    /// Buttons for all ten digits. A path alone proves little: groups without a name leave no trace in it.
    private static func hasNumberPad(at path: [String], in observation: ScreenGuideObservation) -> Bool {
        let digits = observation.elements.lazy.map(\.facts).filter { $0.role == "AXButton" && $0.path == path }
            .flatMap(\.labels).compactMap { $0.count == 1 ? $0.first?.wholeNumberValue : nil }
        return Set(digits).isSuperset(of: 0...9)
    }

    /// A button seldom changes itself. What it did shows in the window, so once a new look shows a change, the
    /// uncertain presses and choices of the latest reply count as having changed it. Not if anything else of that reply
    /// could have: the next attempt must then still ask.
    static func settled(_ records: [ScreenGuideActRecord], unchanged: Int) -> [ScreenGuideActRecord] {
        guard unchanged == 0, let generation = records.last?.step.generation else { return records }
        var result = records
        let reply = records.indices.filter { records[$0].step.generation == generation }
        let isCertain = reply.allSatisfy { index in
            records[index].outcome == .unconfirmed && [.press, .choose, .submit].contains(records[index].step.operation)
                && (records[index].wasAnswered || reply.count == 1)
        }
        guard isCertain else { return records }
        for index in reply { result[index].outcome = .windowChanged }
        return result
    }
}
