import Foundation

/// The app's own words about a run.
public enum ScreenGuideActReport {
    public static func summary(_ end: ScreenGuideActEnd, records: [ScreenGuideActRecord]) -> String {
        let count = records.count { ![.leftToUser, .notDone, .failed, .noSuchApp, .deniedApp, .notCanvas, .notMoved].contains($0.outcome) }
        return [
            ScreenGuideStrings.text(end.messageKey), end.modelText,
            String(format: ScreenGuideStrings.text("Screen Guide Act Steps %d"), count),
        ].compactMap(\.self).joined(separator: " ")
    }

    /// What the offer says about confirming.
    public static func offerNoteKey(for state: ScreenGuideActFeature.State) -> String {
        state.isUnattended && state.mayStartItself ? "Screen Guide Act Unattended Offer Note" : "Screen Guide Act Offer Note"
    }

    /// What a step is done to, in the app's own words. A name cannot add lines or change its reading direction.
    public static func target(of step: ScreenGuideStep) -> String {
        if case let .draw(strokes) = step.operation {
            return String(format: ScreenGuideStrings.text("Screen Guide Act Strokes %d"), strokes.count)
        }
        if case .click = step.operation {
            // What Accessibility found there counts. The model's label is shown only as the model's.
            if let name = step.pointed.first??.name, !name.isEmpty { return ScreenGuideVisibleText.line(name) }
            if !step.facts.name.isEmpty {
                return String(format: ScreenGuideStrings.text("Screen Guide Act Model Says %@"), ScreenGuideVisibleText.line(step.facts.name))
            }
        }
        let name = step.facts.name.isEmpty ? ScreenGuideStrings.text("Screen Guide Act Unnamed") : step.facts.name
        return (step.facts.isMenuItem ? step.facts.path + [name] : [name]).map(ScreenGuideVisibleText.line).joined(separator: " ▸ ")
    }

    /// What the text to be typed takes the place of.
    public static func replaced(by step: ScreenGuideStep) -> String? {
        guard case .replaceText = step.operation, let old = step.facts.value, !old.isEmpty else { return nil }
        return String(format: ScreenGuideStrings.text("Screen Guide Act Replaces %@"), ScreenGuideVisibleText.text(old))
    }

    /// Asks the user to say it again.
    public static func heard(_ heard: ScreenGuideInterjection.Heard) -> String {
        String(format: ScreenGuideStrings.text("Screen Guide Interject Heard %@"), ScreenGuideVisibleText.line(heard.words))
    }

    /// For VoiceOver, with everything that is on screen before Confirm.
    public static func announcement(for state: ScreenGuideActFeature.State) -> String? {
        func describe(_ step: ScreenGuideStep) -> String {
            let typed = step.shownText.map { $0.isEmpty ? ScreenGuideStrings.text("Screen Guide Act Empty Text") : ScreenGuideVisibleText.text($0) }
            return [
                ScreenGuideStrings.text(step.operation.titleKey) + ":",
                target(of: step), step.facts.roleDescription, step.facts.link?.host() ?? "",
                typed ?? "", replaced(by: step) ?? "",
            ].filter { !$0.isEmpty }.joined(separator: " ")
        }
        switch state.stage {
        case .offered, .performing: return nil
        case .looking: return ScreenGuideStrings.text("Screen Guide Act Looking")
        case let .confirming(step, warnings):
            return ([describe(step)] + warnings.map { ScreenGuideStrings.text($0.messageKey) }).joined(separator: ". ")
        case let .previewing(step):
            return [describe(step), ScreenGuideStrings.text("Screen Guide Act Preview")].joined(separator: ". ")
        case let .handingOver(step, reason):
            return [ScreenGuideStrings.text("Screen Guide Act Yourself"), describe(step), ScreenGuideStrings.text(reason.messageKey)]
                .joined(separator: ". ")
        case let .finished(end): return summary(end, records: state.records)
        }
    }
}

public extension ScreenGuideActEnd {
    /// The model's words, which the view keeps apart from the app's.
    var modelText: String? {
        switch self {
        case let .done(text), let .cannot(text): text.isEmpty ? nil : text
        default: nil
        }
    }

    var messageKey: String {
        switch self {
        case .done: "Screen Guide Act End Done"
        case .cannot: "Screen Guide Act End Cannot"
        case .delegated: "Screen Guide Delegate Drafted"
        case .stopped: "Screen Guide Act End Stopped"
        case .expired: "Screen Guide Act End Expired"
        case .badStep, .unavailableStep: "Screen Guide Act End Bad Step"
        case .noProgress: "Screen Guide Act End No Progress"
        case .stepLimit: "Screen Guide Act End Step Limit"
        case .timeLimit: "Screen Guide Act End Time Limit"
        case .modelTimedOut: "Screen Guide Error Timeout"
        case .notAllowed: "Screen Guide Act End Not Allowed"
        case .windowUnavailable: "Screen Guide Error Capture"
        case .appUnavailable: "Screen Guide Act End App Unavailable"
        case .userTookOver: "Screen Guide Act End User Took Over"
        case let .blocked(block): block.messageKey
        case let .model(failure): failure.messageKey
        }
    }
}

public extension ScreenGuideActBlock {
    var messageKey: String {
        switch self {
        case .noAccess: "Screen Guide Act Block Access"
        case .leftApp: "Screen Guide Act Block Left"
        case .deniedApp, .otherProcess: "Screen Guide Act Block App"
        case .secureInput, .password: "Screen Guide Act Block Password"
        case .disabled: "Screen Guide Act Block Disabled"
        case .payment: "Screen Guide Act Block Payment"
        case .permission: "Screen Guide Act Block Permission"
        // Never ends a run.
        case .notCanvas: "Screen Guide Act Outcome Failed"
        }
    }
}

public extension ScreenGuideHandOver {
    var messageKey: String {
        switch self {
        case .deletes: "Screen Guide Act Yourself Deletes"
        case .opensMenu: "Screen Guide Act Yourself Menu"
        }
    }
}

public extension ScreenGuideActWarning {
    var messageKey: String {
        switch self {
        case .deletes: "Screen Guide Act Warning Deletes"
        case .defaultButton: "Screen Guide Act Warning Default"
        case .unnamedField: "Screen Guide Act Warning Unnamed"
        case .mayRepeat: "Screen Guide Act Warning Repeat"
        case .unnamedPoint, .unnamed: "Screen Guide Act Warning Unnamed Point"
        case .sends: "Screen Guide Act Warning Sends"
        case .closes: "Screen Guide Act Warning Closes"
        case .replacesText: "Screen Guide Act Warning Replaces"
        case .changesWallpaper: "Screen Guide Act Warning Wallpaper"
        case .risky: "Screen Guide Act Warning Risky"
        }
    }
}

public extension ScreenGuideActRecord {
    /// The app is said to have refused only what it was asked to do.
    var messageKey: String {
        guard outcome == .failed || outcome == .notCanvas, !step.operation.isScrolling else { return outcome.messageKey }
        if step.isOnDisabled { return "Screen Guide Act Outcome Disabled" }
        let isForPointer = step.operation.isPointer || step.facts.isDisabledItem
        return isForPointer ? ScreenGuideStepOutcome.notDone.messageKey : outcome.messageKey
    }
}

public extension ScreenGuideStepOutcome {
    var messageKey: String {
        switch self {
        case .textMatches: "Screen Guide Act Outcome Text"
        case .changed: "Screen Guide Act Outcome Changed"
        case .gone: "Screen Guide Act Outcome Gone"
        case .windowChanged: "Screen Guide Act Outcome Window"
        case .focused: "Screen Guide Act Outcome Focused"
        case .scrolled: "Screen Guide Act Outcome Scrolled"
        case .unconfirmed: "Screen Guide Act Outcome Unconfirmed"
        case .failed, .notCanvas: "Screen Guide Act Outcome Failed"
        case .leftToUser: "Screen Guide Act Outcome User"
        case .notDone: "Screen Guide Act Outcome Not Done"
        case .notMoved: "Screen Guide Act Outcome Not Moved"
        case .appOpened: "Screen Guide Act Outcome Opened"
        case .appQuit: "Screen Guide Act Outcome Quit"
        case .noSuchApp: "Screen Guide Act Outcome No App"
        case .deniedApp: "Screen Guide Act Outcome Denied App"
        case .clicked: "Screen Guide Act Outcome Clicked"
        case .drawn: "Screen Guide Act Outcome Drawn"
        }
    }
}

public extension ScreenGuideOperation {
    var titleKey: String {
        switch self {
        case .press: "Screen Guide Act Press"
        case .choose: "Screen Guide Act Choose"
        case .focus: "Screen Guide Act Focus"
        case .submit: "Screen Guide Act Submit"
        case .replaceText: "Screen Guide Act Replace"
        case .insertText: "Screen Guide Act Insert"
        case .reveal, .page: "Screen Guide Act Scroll"
        case .openApp: "Screen Guide Act Open App"
        case .quitApp: "Screen Guide Act Quit App"
        case let .click(_, count): count == 2 ? "Screen Guide Act Double Click" : "Screen Guide Act Click"
        case .draw: "Screen Guide Act Draw"
        }
    }
}
