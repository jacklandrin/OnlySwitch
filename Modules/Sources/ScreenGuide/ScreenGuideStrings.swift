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
        "Screen Guide Error Reply", "Screen Guide Error Capture", "Screen Guide Error Request", "Screen Guide Error Busy", "Screen Guide Error Usage Limit", "Screen Guide Act Model Busy",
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
        "Screen Guide Open Listening", "Screen Guide Open Listening Footer", "Screen Guide Open Listening Explain Title",
        "Screen Guide Open Listening Explain Message", "Screen Guide Open Listening On", "Screen Guide Open Listening Paused",
        "Screen Guide Open Listening By Hand", "Screen Guide Open Listening End", "Screen Guide Open Notice Model",
        "Screen Guide Open Notice Act Model", "Screen Guide Open Notice Changed",
        "Screen Guide Act", "Screen Guide Act Footer", "Screen Guide Act Needs Accessibility",
        "Screen Guide Act Explain Title", "Screen Guide Act Explain Message", "Screen Guide Act Turn On",
        "Screen Guide Act Model", "Screen Guide Act Model Same", "Screen Guide Act Model Footer",
        "Screen Guide Act Unattended", "Screen Guide Act Unattended Footer", "Screen Guide Act Unattended Explain Title",
        "Screen Guide Act Unattended Explain Message", "Screen Guide Act Unattended Offer Note", "Screen Guide Act Preview",
        "Screen Guide Act Offer %@", "Screen Guide Act Offer Note", "Screen Guide Act Start", "Screen Guide Act Looking",
        "Screen Guide Act Performing", "Screen Guide Act Stopping", "Screen Guide Act Stop", "Screen Guide Act Stop Hint",
        "Screen Guide Act Continue", "Screen Guide Act Press", "Screen Guide Act Choose", "Screen Guide Act Focus",
        "Screen Guide Act Submit",
        "Screen Guide Act Replace", "Screen Guide Act Insert", "Screen Guide Act Scroll", "Screen Guide Act Replaces %@",
        "Screen Guide Act Empty Text", "Screen Guide Act Characters %d", "Screen Guide Act Unnamed", "Screen Guide Act Model Says %@",
        "Screen Guide Act Warning Default", "Screen Guide Act Warning Unnamed", "Screen Guide Act Warning Repeat",
        "Screen Guide Act Warning Deletes", "Screen Guide Act Warning Sends", "Screen Guide Act Warning Closes",
        "Screen Guide Act Warning Replaces", "Screen Guide Act Warning Wallpaper", "Screen Guide Act Warning Risky",
        "Screen Guide Act Yourself", "Screen Guide Act Yourself Deletes", "Screen Guide Act Yourself Menu",
        "Screen Guide Act Outcome Text", "Screen Guide Act Outcome Changed",
        "Screen Guide Act Outcome Gone", "Screen Guide Act Outcome Window", "Screen Guide Act Outcome Focused",
        "Screen Guide Act Outcome Scrolled", "Screen Guide Act Outcome Unconfirmed", "Screen Guide Act Outcome Failed", "Screen Guide Act Outcome Disabled",
        "Screen Guide Act Outcome User", "Screen Guide Act Outcome Not Done", "Screen Guide Act Outcome Not Moved", "Screen Guide Act Steps %d",
        "Screen Guide Act End Done", "Screen Guide Act End Cannot", "Screen Guide Act End Stopped",
        "Screen Guide Act End Expired", "Screen Guide Act End Bad Step", "Screen Guide Act End No Progress",
        "Screen Guide Act End Step Limit", "Screen Guide Act End Time Limit", "Screen Guide Act End Not Allowed",
        "Screen Guide Act Block Access", "Screen Guide Act Block Left", "Screen Guide Act Block App",
        "Screen Guide Act Block Password", "Screen Guide Act Block Payment", "Screen Guide Act Block Permission",
        "Screen Guide Act Block Disabled",
        "Screen Guide Act Open App", "Screen Guide Act Quit App", "Screen Guide Act Click", "Screen Guide Act Double Click",
        "Screen Guide Act Draw", "Screen Guide Act Strokes %d", "Screen Guide Act Outcome Opened", "Screen Guide Act Outcome Quit",
        "Screen Guide Act Outcome No App", "Screen Guide Act Outcome Denied App", "Screen Guide Act Outcome Clicked",
        "Screen Guide Act Outcome Drawn", "Screen Guide Act Warning Unnamed Point", "Screen Guide Act End App Unavailable",
        "Screen Guide Act End User Took Over", "Screen Guide Act Offer Any", "Screen Guide Act Messages",
        "Screen Guide Interject Placeholder", "Screen Guide Interject Send", "Screen Guide Interject Hint", "Screen Guide Interject Hint Confirm", "Screen Guide Interject Hint Continue", "Screen Guide Interject Heard %@",
        "Screen Guide Interject Listening",
        "Screen Guide Answering", "Screen Guide Answer Incomplete", "Screen Guide New Conversation", "Screen Guide Follow Up",
        "Screen Guide Teach Offer", "Screen Guide Teach Offer Note", "Screen Guide Teach Looking", "Screen Guide Teach Watching",
        "Screen Guide Teach Next", "Screen Guide Teach Step %d", "Screen Guide Teach Not Done", "Screen Guide Teach Caution",
        "Screen Guide Teach Pause Secret", "Screen Guide Teach Pause App", "Screen Guide Teach Pause Own",
        "Screen Guide Teach Pause Window", "Screen Guide Teach End Done", "Screen Guide Teach End Cannot",
        "Screen Guide Teach End Expired", "Screen Guide Teach End No Progress",
        "Screen Guide App Control", "Screen Guide App Control Footer", "Screen Guide App Choose", "Screen Guide App Quit %@",
        "Screen Guide App Quit Note", "Screen Guide App Quit Confirm", "Screen Guide App Opening %@", "Screen Guide App Quitting %@",
        "Screen Guide App Opened %@", "Screen Guide App Open Unconfirmed %@", "Screen Guide App Open Failed %@",
        "Screen Guide App Did Quit %@", "Screen Guide App Still Open %@", "Screen Guide App Quit Failed %@",
        "Screen Guide App Not Running %@", "Screen Guide App Cannot Quit %@", "Screen Guide App Not Found",
        "Screen Guide App None Running", "Screen Guide App Interrupted", "Screen Guide App Turned Off",
        "Screen Guide Memory", "Screen Guide Memory Ask", "Screen Guide Memory Empty", "Screen Guide Memory Example",
        "Screen Guide Memory Failed", "Screen Guide Memory Footer", "Screen Guide Memory List", "Screen Guide Memory Local Only",
        "Screen Guide Memory Off", "Screen Guide Memory Not Deleted", "Screen Guide Memory Saved", "Screen Guide Memory Secret", "Screen Guide Memory Too Long",
        "Screen Guide Memory Too Many", "Screen Guide Memory Use",
        "Screen Guide Delegate", "Screen Guide Delegate Footer", "Screen Guide Delegate Explain Title",
        "Screen Guide Delegate Explain Message", "Screen Guide Delegate Drafted", "Screen Guide Delegate Title",
        "Screen Guide Delegate Project", "Screen Guide Delegate Agent", "Screen Guide Delegate Choose",
        "Screen Guide Delegate Text", "Screen Guide Delegate Note", "Screen Guide Delegate Create",
        "Screen Guide Delegate Too Long", "Screen Guide Delegate Loading", "Screen Guide Delegate Creating",
        "Screen Guide Delegate Created", "Screen Guide Delegate Uncertain", "Screen Guide Delegate Open",
        "Screen Guide Delegate Not Running", "Screen Guide Delegate Not Installed", "Screen Guide Delegate Refused",
        "Screen Guide Delegate Unreadable", "Screen Guide Delegate No Projects",
        "Screen Guide Delegate No Agents", "Screen Guide Delegate Needs Setup",
        "Cancel", "Open System Settings", "Add", "Delete", "Edit", "Save", "Show in Finder",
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
        case .rateLimited: "Screen Guide Error Busy"
        case .usageLimitReached: "Screen Guide Error Usage Limit"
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
