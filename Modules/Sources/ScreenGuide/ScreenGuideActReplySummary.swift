/// How one reply of a run went, for the log. Fixed words and numbers only, so it may be logged in public.
struct ScreenGuideActReplySummary: Equatable, Sendable {
    /// Why nothing more of the reply was used.
    enum End: Equatable, Sendable {
        case complete, wantsPicture, badLine, failed, repeatedControl, mayNotFollow, message, stopped, stale, moved, handedOver
        case outcome(ScreenGuideStepOutcome)
    }

    var steps: Int
    var taken: Int
    var end: End
    var hasPicture: Bool
    var controls: Int

    /// "steps 5, taken 3, ended outcome(windowChanged), picture yes, controls 41".
    var text: String {
        let ended = switch end {
        case .complete: "complete"
        case .wantsPicture: "wantsPicture"
        case .badLine: "badLine"
        case .failed: "failed"
        case .repeatedControl: "repeatedControl"
        case .mayNotFollow: "mayNotFollow"
        case .message: "message"
        case .stopped: "stopped"
        case .stale: "stale"
        case .moved: "moved"
        case .handedOver: "handedOver"
        case let .outcome(outcome): "outcome(\(outcome.rawValue))"
        }
        return "steps \(steps), taken \(taken), ended \(ended), picture \(hasPicture ? "yes" : "no"), controls \(controls)"
    }
}
