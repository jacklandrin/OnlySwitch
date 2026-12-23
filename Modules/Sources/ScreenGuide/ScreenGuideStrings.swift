import Extensions

/// Every user-facing Screen Guide key, so the localization test can check the catalog.
public enum ScreenGuideStrings {
    public static let keys = [
        "Screen Guide", "Screen Guide Ask", "Screen Guide Placeholder", "Screen Guide Send", "Screen Guide Thinking",
        "Screen Guide Capture", "Screen Guide Window", "Screen Guide Display",
        "Screen Guide Consent Title", "Screen Guide Consent Message %@", "Screen Guide Consent Accept",
        "Screen Guide Recording Message", "Screen Guide Recording Allow",
        "Screen Guide No Model", "Screen Guide Choose Model", "Screen Guide Ask Again", "Screen Guide Retry",
        "Screen Guide Close", "Screen Guide Highlight Announcement",
        "Screen Guide Error Credentials", "Screen Guide Error Vision", "Screen Guide Error Timeout",
        "Screen Guide Error Reply", "Screen Guide Error Capture", "Screen Guide Error Request",
        "Screen Guide Shortcut", "Screen Guide Shortcut Footer", "Screen Guide Model", "Screen Guide Permissions",
        "Screen Guide Screen Recording", "Screen Guide Accessibility", "Screen Guide Permissions Footer",
        "Screen Guide Allowed", "Screen Guide Allow", "Screen Guide Reset Consent", "Screen Guide Consent Footer",
        "Screen Guide Preparing", "Screen Guide Listening", "Screen Guide Release Hint", "Screen Guide Transcribing",
        "Screen Guide Microphone Message", "Screen Guide Microphone Denied", "Screen Guide Microphone Allow",
        "Screen Guide Type Instead", "Screen Guide Speech Unsupported", "Screen Guide Speech Download Message",
        "Screen Guide Speech Download", "Screen Guide Speech Downloading",
        "Screen Guide Voice Error No Speech", "Screen Guide Voice Error No Input", "Screen Guide Voice Error Muted",
        "Screen Guide Voice Error Device", "Screen Guide Voice Error Recording", "Screen Guide Voice Error Download",
        "Screen Guide Plan Title", "Screen Guide Plan Confirm", "Screen Guide Plan Decline", "Screen Guide Plan Results",
        "Screen Guide Plan On", "Screen Guide Plan Off", "Screen Guide Plan Bluetooth Warning",
        "Screen Guide Outcome Changed", "Screen Guide Outcome Already", "Screen Guide Outcome Unconfirmed",
        "Screen Guide Outcome Failed", "Screen Guide Outcome Unavailable", "Screen Guide Outcome Setup",
        "Screen Guide Talk Shortcut", "Screen Guide Talk Footer", "Screen Guide Speech Language",
        "Screen Guide Speech Language App", "Screen Guide Speak Replies", "Screen Guide Speak Replies Footer",
        "Screen Guide Switch Control", "Screen Guide Switch Control Footer", "Screen Guide Microphone",
        "Cancel", "Open System Settings",
    ]

    public static func text(_ key: String) -> String { key.localized() }
}

public extension ScreenGuideFailure {
    var messageKey: String {
        switch self {
        case .noModel: "Screen Guide No Model"
        case .missingCredentials: "Screen Guide Error Credentials"
        case .screenRecordingDenied: "Screen Guide Recording Message"
        case .visionUnsupported: "Screen Guide Error Vision"
        case .timedOut: "Screen Guide Error Timeout"
        case .badReply: "Screen Guide Error Reply"
        case .captureFailed: "Screen Guide Error Capture"
        case .requestFailed: "Screen Guide Error Request"
        }
    }
}

public extension ScreenGuideVoiceFailure {
    var messageKey: String {
        switch self {
        case .noSpeech: "Screen Guide Voice Error No Speech"
        case .noInput: "Screen Guide Voice Error No Input"
        case .microphoneMuted: "Screen Guide Voice Error Muted"
        case .deviceChanged: "Screen Guide Voice Error Device"
        case .recordingFailed: "Screen Guide Voice Error Recording"
        case .downloadFailed: "Screen Guide Voice Error Download"
        }
    }
}

public extension ScreenGuideActionOutcome {
    var messageKey: String {
        switch self {
        case .changed: "Screen Guide Outcome Changed"
        case .alreadySet: "Screen Guide Outcome Already"
        case .unconfirmed: "Screen Guide Outcome Unconfirmed"
        case .failed: "Screen Guide Outcome Failed"
        case .unavailable: "Screen Guide Outcome Unavailable"
        case .needsSetup: "Screen Guide Outcome Setup"
        }
    }
}
