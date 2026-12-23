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
