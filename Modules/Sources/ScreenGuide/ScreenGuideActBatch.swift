/// The rules for running several steps of one reply.
public enum ScreenGuideActBatch {
    /// Whether the next step of the same reply may follow. After anything else the window is looked at again.
    public static func continues(
        after operation: ScreenGuideOperation, outcome: ScreenGuideStepOutcome, wasAnswered: Bool
    ) -> Bool {
        guard wasAnswered else { return false }
        return switch outcome {
        case .textMatches, .focused, .changed: true
        // A calculator's key never changes itself.
        case .unconfirmed: operation == .press
        case .gone, .windowChanged, .scrolled, .failed, .leftToUser, .notDone: false
        }
    }

    /// A button seldom changes itself. What it did shows in the window, so once a new look shows a change, the
    /// uncertain presses and choices of the latest reply count as having changed it.
    static func settled(_ records: [ScreenGuideActRecord], unchanged: Int) -> [ScreenGuideActRecord] {
        guard unchanged == 0, let generation = records.last?.step.generation else { return records }
        var result = records
        let reply = records.indices.filter { records[$0].step.generation == generation }
        for index in reply where records[index].outcome == .unconfirmed
            && [.press, .choose].contains(records[index].step.operation)
            // The change could be the work of another step of the reply, or of the user.
            && (records[index].wasAnswered || reply.count == 1)
            && !records[index...].contains(where: { $0.step.generation == generation && $0.outcome == .leftToUser }) {
            result[index].outcome = .windowChanged
        }
        return result
    }
}
