import CoreGraphics
import Foundation

/// Compares what Accessibility said at two moments.
public enum ScreenGuideActStepCheck {
    private static let tolerance: CGFloat = 4

    /// Whether the control is still exactly what the user confirmed. Focus and the caret may move by themselves,
    /// except where text is inserted at the caret.
    public static func isUnchanged(
        _ shown: ScreenGuideElementFacts, _ live: ScreenGuideElementFacts, for operation: ScreenGuideOperation,
        ignoresDialog: Bool = false
    ) -> Bool {
        guard abs(shown.frame.minX - live.frame.minX) <= tolerance, abs(shown.frame.minY - live.frame.minY) <= tolerance,
              abs(shown.frame.width - live.frame.width) <= tolerance, abs(shown.frame.height - live.frame.height) <= tolerance
        else { return false }
        var live = live
        live.frame = shown.frame
        live.isFocused = shown.isFocused
        if ignoresDialog { live.dialogTexts = shown.dialogTexts }
        if case .insertText = operation {} else { live.selection = shown.selection }
        return live == shown
    }

    /// The field's contents if the text arrives unaltered, or nil when that cannot be known.
    public static func expectedText(for operation: ScreenGuideOperation, before: ScreenGuideElementFacts) -> String? {
        switch operation {
        case let .replaceText(text): return text
        case let .insertText(text):
            guard !before.hasLongValue, let caret = before.selection, caret.isEmpty else { return nil }
            let old = (before.value ?? "") as NSString
            guard caret.lowerBound <= old.length else { return nil }
            return old.replacingCharacters(in: NSRange(location: caret.lowerBound, length: 0), with: text)
        default: return nil
        }
    }

    /// `after` is nil when the control no longer exists. Says only what can be seen.
    public static func outcome(
        of operation: ScreenGuideOperation, before: ScreenGuideElementFacts, after: ScreenGuideElementFacts?, windowChanged: Bool
    ) -> ScreenGuideStepOutcome {
        switch operation {
        case .replaceText, .insertText:
            guard let after, !after.hasLongValue, let expected = expectedText(for: operation, before: before) else { return .unconfirmed }
            return (after.value ?? "") == expected ? .textMatches : .unconfirmed
        case .focus:
            return after?.isFocused == true ? .focused : .unconfirmed
        case .reveal, .page:
            guard let after else { return .unconfirmed }
            return after != before ? .scrolled : .unconfirmed
        case .press, .choose, .submit:
            if windowChanged { return .windowChanged }
            guard let after else { return .gone }
            return isUnchanged(before, after, for: operation) ? .unconfirmed : .changed
        case .openApp, .quitApp, .click, .draw: return .unconfirmed
        }
    }
}
