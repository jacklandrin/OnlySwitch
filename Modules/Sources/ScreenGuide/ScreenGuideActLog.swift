import Extensions
import os

/// What a run waits for and why it ends, for the log. Fixed words and numbers only: nothing the user or the model said, and
/// nothing that is on the screen.
enum ScreenGuideActLog {
    enum Answer: String { case button, voice, message, moved }

    static func waits(_ stage: ScreenGuideActFeature.Stage) {
        guard let text = text(stage) else { return }
        Logger.screenGuide.notice("Act waits: \(text, privacy: .public)")
    }

    static func answered(_ answer: Answer) {
        Logger.screenGuide.notice("Act wait ended: \(answer.rawValue, privacy: .public)")
    }

    static func ended(_ end: ScreenGuideActEnd, in state: ScreenGuideActFeature.State) {
        let wasWaiting = state.isWaiting ? "yes" : "no"
        Logger.screenGuide.notice(
            "Act run ended: \(end.logName, privacy: .public), waiting \(wasWaiting, privacy: .public), steps \(state.records.count, privacy: .public)"
        )
    }

    /// "confirm draw, warnings deletes+mayRepeat" or "user does press, because closes". Nil when nothing is waited for.
    static func text(_ stage: ScreenGuideActFeature.Stage) -> String? {
        switch stage {
        case let .confirming(step, warnings):
            "confirm \(step.operation.modelName), warnings \(warnings.isEmpty ? "none" : warnings.map(\.rawValue).joined(separator: "+"))"
        case let .handingOver(step, reason): "user does \(step.operation.modelName), because \(reason.rawValue)"
        default: nil
        }
    }
}

extension ScreenGuideActEnd {
    /// Without the model's words.
    var logName: String {
        switch self {
        case .done: "done"
        case .cannot: "cannot"
        case .delegated: "delegated"
        case .stopped: "stopped"
        case .expired: "expired"
        case .badStep: "badStep"
        case .unavailableStep: "unavailableStep"
        case .noProgress: "noProgress"
        case .stepLimit: "stepLimit"
        case .timeLimit: "timeLimit"
        case .modelTimedOut: "modelTimedOut"
        case .notAllowed: "notAllowed"
        case .windowUnavailable: "windowUnavailable"
        case .appUnavailable: "appUnavailable"
        case .userTookOver: "userTookOver"
        case let .blocked(block): "blocked(\(block.rawValue))"
        // The cases of a failure carry nothing.
        case let .model(failure): "model(\(failure))"
        }
    }
}
