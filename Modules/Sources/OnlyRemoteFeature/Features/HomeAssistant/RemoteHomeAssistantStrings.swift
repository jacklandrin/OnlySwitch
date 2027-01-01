import RemoteCore

/// Every localized key of the Home Assistant tab, its modules and its paywall.
/// `RemoteHomeAssistantLocalizationTests` checks each is translated.
///
/// Words for states have keys of their own, the same as in the catalog of the Mac.
enum RemoteHomeAssistantStrings {
    static let keys: [String] = page + controls + failures + states + plus + reused

    private static let page = [
        "Home Assistant",
        "This Mac needs a newer OnlySwitch version to use Home Assistant.",
        "Home Assistant is not set up",
        "Connect to your Home Assistant server in the settings of OnlySwitch on your Mac.",
        "No devices selected",
        "Choose the devices to show here in the Home Assistant settings of OnlySwitch on your Mac.",
        "Home Assistant is offline",
        "Your Mac cannot reach Home Assistant. It tries again by itself.",
        "Home Assistant needs attention on your Mac",
        "Open the Home Assistant settings of OnlySwitch on your Mac.",
        "Not found in Home Assistant",
        "Search Devices", "No matching devices", "Other Devices",
    ]

    private static let controls = ["Press", "Sending command", "Clear text"]

    private static let failures = [
        "Not confirmed. Check the device.", "Home Assistant refused the command.",
        "This is not possible with this device.",
    ]

    private static let states = [
        "Home Assistant State On", "Home Assistant State Off", "Home Assistant State Unknown",
        "Home Assistant State Open", "Home Assistant State Closed",
        "Home Assistant State Locked", "Home Assistant State Unlocked",
        "Home Assistant State Home", "Home Assistant State Away",
    ]

    private static let plus = [
        "Home Assistant requires an active OnlyRemote Plus subscription.",
        "Control the Home Assistant devices you chose in OnlySwitch on your Mac.",
        "Unlimited Customize controls, Sound Mixer, Brightness, Menu Bar Spacing, Home Assistant, Screenshots & Record, Aphrodite personal tools, advanced trackpad gestures and Skywalk Microphone.",
    ]

    /// Already in the catalog. "Connecting…" and "Run" lack an English entry there.
    static let reused = [
        "Connecting…", "Run", "Unavailable", "Brightness", "Loading", "Expanded", "Collapsed",
        "No Mac Selected", "Select a paired Mac from the navigation bar.", "The selected Mac is offline.",
    ]

    static func key(for failure: RemoteHomeAssistantCommandResult.Failure) -> String {
        switch failure {
        case .notFound: "Not found in Home Assistant"
        case .notSupported: "This is not possible with this device."
        case .unavailable: "Unavailable"
        case .notConnected: "Home Assistant is offline"
        case .rejected: "Home Assistant refused the command."
        case .unconfirmed: "Not confirmed. Check the device."
        }
    }

    /// `nil` for `.ready`, and for `.loading`, which shows only progress.
    static func key(for status: RemoteHomeAssistantTile.Status) -> String? {
        switch status {
        case .ready, .loading: nil
        case .macOffline: "The selected Mac is offline."
        case .needsUpgrade: "This Mac needs a newer OnlySwitch version to use Home Assistant."
        case .notConfigured: "Home Assistant is not set up"
        case .connecting: "Connecting…"
        case .offline: "Home Assistant is offline"
        case .needsAttention: "Home Assistant needs attention on your Mac"
        case .missing: "Not found in Home Assistant"
        }
    }

    /// The headline above the list, or of the page without one.
    static func key(for notice: RemoteHomeAssistantPage.Notice) -> String {
        switch notice {
        case .connecting: "Connecting…"
        case .offline: "Home Assistant is offline"
        case .needsAttention: "Home Assistant needs attention on your Mac"
        }
    }

    /// What the user can do about it. `nil` while connecting.
    static func detailKey(for notice: RemoteHomeAssistantPage.Notice) -> String? {
        switch notice {
        case .connecting: nil
        case .offline: "Your Mac cannot reach Home Assistant. It tries again by itself."
        case .needsAttention: "Open the Home Assistant settings of OnlySwitch on your Mac."
        }
    }

    /// `nil` for a state that is shown as Home Assistant sends it. `not_home` is "Away".
    static func key(forState state: String) -> String? {
        switch state {
        case "on": "Home Assistant State On"
        case "off": "Home Assistant State Off"
        case "unknown": "Home Assistant State Unknown"
        case "open": "Home Assistant State Open"
        case "closed": "Home Assistant State Closed"
        case "locked": "Home Assistant State Locked"
        case "unlocked": "Home Assistant State Unlocked"
        case "home": "Home Assistant State Home"
        case "not_home": "Home Assistant State Away"
        case "unavailable": "Unavailable"
        default: nil
        }
    }
}
