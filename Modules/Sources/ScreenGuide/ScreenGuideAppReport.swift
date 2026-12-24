import Foundation

/// The app's own words about opening and quitting apps.
public enum ScreenGuideAppReport {
    /// A name cannot add lines, change its reading direction or push the buttons off the screen.
    public static func name(_ title: String) -> String { ScreenGuideData.limited(ScreenGuideVisibleText.line(title), to: 80) }

    public static func text(_ result: ScreenGuideAppResult) -> String { text(result.outcome.messageKey, result.title ?? "") }

    public static func text(_ key: String, _ title: String) -> String {
        // Not a format, because a name can contain anything.
        ScreenGuideStrings.text(key).replacingOccurrences(of: "%@", with: name(title))
    }

    /// For VoiceOver, with everything that is on screen before Quit.
    public static func announcement(for state: ScreenGuideAppFeature.State) -> String? {
        switch state.stage {
        case .matched: nil
        case let .choosing(apps):
            ([ScreenGuideStrings.text("Screen Guide App Choose")] + apps.map { name($0.title) }).joined(separator: " ")
        case let .confirming(app):
            [text("Screen Guide App Quit %@", app.title), ScreenGuideStrings.text("Screen Guide App Quit Note")].joined(separator: " ")
        case let .running(app): text(state.operation.progressKey, app.title)
        case let .finished(result): text(result)
        }
    }
}

public extension ScreenGuideAppRequest.Operation {
    var progressKey: String {
        switch self {
        case .open: "Screen Guide App Opening %@"
        case .quit: "Screen Guide App Quitting %@"
        }
    }
}

public extension ScreenGuideAppOutcome {
    var messageKey: String {
        switch self {
        case .opened: "Screen Guide App Opened %@"
        case .openUnconfirmed: "Screen Guide App Open Unconfirmed %@"
        case .openFailed: "Screen Guide App Open Failed %@"
        case .didQuit: "Screen Guide App Did Quit %@"
        case .stillOpen: "Screen Guide App Still Open %@"
        case .quitFailed: "Screen Guide App Quit Failed %@"
        case .notRunning: "Screen Guide App Not Running %@"
        case .cannotQuit: "Screen Guide App Cannot Quit %@"
        case .notFound: "Screen Guide App Not Found"
        case .noneRunning: "Screen Guide App None Running"
        case .interrupted: "Screen Guide App Interrupted"
        case .turnedOff: "Screen Guide App Turned Off"
        }
    }
}
