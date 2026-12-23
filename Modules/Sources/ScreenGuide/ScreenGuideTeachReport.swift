/// The app's own words about a lesson.
public enum ScreenGuideTeachReport {
    public static func summary(_ end: ScreenGuideTeachEnd) -> String {
        [ScreenGuideStrings.text(end.messageKey), end.modelText].compactMap(\.self).joined(separator: " ")
    }

    /// For VoiceOver, which cannot see the highlight: the instruction and what the control is called.
    public static func announcement(for state: ScreenGuideTeachFeature.State) -> String? {
        switch state.stage {
        case .offered: return nil
        case .looking: return ScreenGuideStrings.text("Screen Guide Teach Looking")
        case let .showing(step):
            var parts = [title(of: state), step.instruction]
            if state.repeats > 1 { parts.insert(ScreenGuideStrings.text("Screen Guide Teach Not Done"), at: 0) }
            if step.needsCaution { parts.append(ScreenGuideStrings.text("Screen Guide Teach Caution")) }
            if let control = control(of: step) { parts.append(control) }
            return parts.joined(separator: ". ")
        case let .paused(pause): return ScreenGuideStrings.text(pause.messageKey)
        case let .finished(end): return summary(end)
        }
    }

    /// Says where the words come from.
    public static func title(of state: ScreenGuideTeachFeature.State) -> String {
        String(format: ScreenGuideStrings.text("Screen Guide Teach Step %d"), state.steps.count)
    }

    /// From Accessibility, never from the model.
    public static func control(of step: ScreenGuideTeachStep) -> String? {
        guard let name = step.aim.name.map(ScreenGuideVisibleText.line), !name.isEmpty else { return nil }
        return [name, ScreenGuideVisibleText.line(step.aim.roleDescription)].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

public extension ScreenGuideTeachEnd {
    var modelText: String? {
        switch self {
        case let .done(text), let .cannot(text): text.isEmpty ? nil : text
        default: nil
        }
    }

    var messageKey: String {
        switch self {
        case .done: "Screen Guide Teach End Done"
        case .cannot: "Screen Guide Teach End Cannot"
        case .stopped: "Screen Guide Act End Stopped"
        case .expired: "Screen Guide Teach End Expired"
        case .noProgress: "Screen Guide Teach End No Progress"
        case .stepLimit: "Screen Guide Act End Step Limit"
        case .timeLimit: "Screen Guide Act End Time Limit"
        case .notAllowed: "Screen Guide Act End Not Allowed"
        }
    }
}

public extension ScreenGuideTeachPause {
    var messageKey: String {
        switch self {
        case .secret: "Screen Guide Teach Pause Secret"
        case .deniedApp: "Screen Guide Teach Pause App"
        case .ownApp: "Screen Guide Teach Pause Own"
        case .noWindow: "Screen Guide Teach Pause Window"
        case let .failed(failure): failure.messageKey
        }
    }
}
