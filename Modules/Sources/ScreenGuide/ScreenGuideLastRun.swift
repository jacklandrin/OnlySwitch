import Foundation

/// A run that has ended, kept in memory while the conversation lasts, so that "go on" and "try again" can take it up.
struct ScreenGuideLastRun: Equatable, Sendable {
    /// The user's words, oldest first.
    var messages: [String]
    var records: [ScreenGuideActRecord]
    /// The model's own judgement.
    var wasDone: Bool
    /// Who was asked for its steps. What the apps showed goes to nobody else.
    var destinationID: String
    /// Who was asked the first message, which may be another provider.
    var askedID: String?
    var generation: Int
    var eraser: ScreenGuideActEraser
    var pictureRequests: [Int32: Int]
    /// The open microphone was heard in it.
    var quitsByHand: Bool

    /// Nil for a run that has not ended, that never asked a model, or that must be forgotten.
    init?(_ run: ScreenGuideActFeature.State) {
        guard case let .finished(end) = run.stage, let destinationID = run.destinationID, !run.isForgotten else { return nil }
        messages = run.messages; records = run.records; self.destinationID = destinationID; askedID = run.askedID
        generation = run.generation; eraser = run.eraser; pictureRequests = run.pictureRequests
        quitsByHand = run.quitsByHand
        wasDone = switch end {
        case .done, .delegated: true
        default: false
        }
    }
}

extension ScreenGuideLastRun {
    func wasSeen(by id: String) -> Bool { destinationID == id || askedID == id }

    /// What the user said during the run went only to the provider that was asked for its steps.
    func messages(for id: String) -> [String] {
        if destinationID != id { return Array(messages.prefix(1)) }
        return messages.count > 6 ? Array(messages.prefix(1) + messages.suffix(5)) : messages
    }
}

/// The messages of a run that were already there when it was taken up again.
struct ScreenGuideActEarlier: Equatable, Sendable {
    var messages: Int
    var wasDone: Bool
    /// Nobody else may be asked now, also when the model is changed after the offer.
    var destinationID: String
}

extension ScreenGuideActFeature.State {
    /// The words of the new question come after those of the earlier run, as if they had been said during it.
    mutating func takeUp(_ run: ScreenGuideLastRun) {
        messages = run.messages + messages
        askedID = run.askedID
        records = run.records
        earlier = ScreenGuideActEarlier(messages: run.messages.count, wasDone: run.wasDone, destinationID: run.destinationID)
        // One more, so that no old step counts as the one just taken.
        generation = run.generation + 1
        looksAtMessage = generation
        budgetStart = records.count
        stepMessage = messages.count
        eraser = run.eraser
        eraser.takeUp(after: records)
        pictureRequests = run.pictureRequests
        // The old words can still name an app to quit.
        quitsByHand = quitsByHand || run.quitsByHand
    }
}

extension ScreenGuideFeature {
    /// The last run, if the question may take it up. Not when a run now would ask another provider than that one did, or when the
    /// question goes to one that has seen none of it.
    static func continuable(
        _ run: ScreenGuideLastRun?, askedBy destinationID: String, _ model: ScreenGuideModelClient, _ preferences: ScreenGuidePreferencesClient
    ) -> ScreenGuideLastRun? {
        guard let run, run.wasSeen(by: destinationID), let choice = preferences.actModel() ?? model.selected(),
              model.destinationOf(choice)?.id == run.destinationID else { return nil }
        return run
    }
}
