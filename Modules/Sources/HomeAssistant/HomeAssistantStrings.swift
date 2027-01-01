import Foundation

/// Every localization key of the Mac part. `HomeAssistantLocalizationTests` requires each to be translated
/// in all supported languages.
///
/// Words for states have keys of their own: "Open" and "Home" already exist or read differently elsewhere.
public enum HomeAssistantStrings {
    public static let keys: [String] = page + phases + failures + addressErrors + commandErrors + states + modules + reused

    private static let page = [
        "Home Assistant", "Home Assistant Address", "Access Token", "Saved in Keychain",
        "Enter a new token to replace it.",
        "In Home Assistant, open your profile, then Security, and create a long-lived access token. It is shown only once.",
        "Use a Home Assistant user without administrator rights if possible.",
        "Connect", "Remove Server", "Show hidden and diagnostic entities",
        "Search Devices", "No matching devices", "No devices found", "No devices selected",
        "Devices", "Choose Devices", "Other Devices", "Press", "Open Settings",
        "Connect without encryption?",
        "The connection to %@ is not encrypted. Others on the way can read the access token and control your home.",
        "Connect Anyway", "Sending command",
        "Remove the Home Assistant server?",
        "The access token is deleted from the Keychain. Nothing changes in Home Assistant.",
    ]

    private static let phases = [
        "Connect to your Home Assistant server in Settings.",
        "Enter an access token for this address.",
        "Connecting…", "Loading devices…", "Connected", "Not connected", "Trying again…",
        "Home Assistant did not accept the token.",
    ]

    private static let failures = [
        "Home Assistant cannot be reached. Check the address and whether it is running.",
        "For a local address, also check System Settings → Privacy & Security → Local Network.",
        "The certificate of this address is not trusted. A private certificate authority can be trusted in Keychain Access.",
        "There is no Home Assistant at this address.",
        "Home Assistant sent more data than OnlySwitch can process.",
        "Home Assistant sent an unexpected answer.",
        "The access token could not be read from the Keychain.",
        "The access token could not be saved in the Keychain. Nothing was changed.",
        "The access token could not be removed from the Keychain. The server was kept.",
    ]

    private static let addressErrors = [
        "Enter the address of Home Assistant.",
        "The address must start with http:// or https://.",
        "Remove the user name and password from the address.",
        "This address is not valid.",
    ]

    private static let commandErrors = [
        "Home Assistant is offline", "Not confirmed. Check the device.", "Home Assistant refused the command.",
        "This is not possible with this device.",
    ]

    private static let states = [
        "Home Assistant State On", "Home Assistant State Off", "Home Assistant State Unknown",
        "Home Assistant State Open", "Home Assistant State Closed",
        "Home Assistant State Locked", "Home Assistant State Unlocked",
        "Home Assistant State Home", "Home Assistant State Away",
    ]

    /// Modules of Only Control.
    private static let modules = ["Not found in Home Assistant"]

    /// Already in the catalog.
    private static let reused = [
        "Unavailable", "Refresh", "Cancel", "Retry", "Run", "Brightness", "Status", "Open System Settings",
        "Expanded", "Collapsed",
    ]

    /// A key for every reason why there is no connection.
    public static func key(for failure: HomeAssistantFailure) -> String {
        switch failure {
        case .unreachable: "Home Assistant cannot be reached. Check the address and whether it is running."
        case .certificate:
            "The certificate of this address is not trusted. A private certificate authority can be trusted in Keychain Access."
        case .notHomeAssistant: "There is no Home Assistant at this address."
        case .messageTooLarge: "Home Assistant sent more data than OnlySwitch can process."
        case .protocolError: "Home Assistant sent an unexpected answer."
        case .credentialUnavailable: "The access token could not be read from the Keychain."
        }
    }

    public static func key(for error: HomeAssistantAddressError) -> String {
        switch error {
        case .empty: "Enter the address of Home Assistant."
        case .unsupportedScheme: "The address must start with http:// or https://."
        case .userInfoNotAllowed: "Remove the user name and password from the address."
        case .invalid: "This address is not valid."
        }
    }

    public static func key(for error: HomeAssistantCommandError) -> String {
        switch error {
        case .notSupported, .invalidValue: "This is not possible with this device."
        case .unavailable: "Unavailable"
        case .notConnected: "Home Assistant is offline"
        case .unconfirmed: "Not confirmed. Check the device."
        case .rejected: "Home Assistant refused the command."
        }
    }

    public static func key(for emptyState: HomeAssistantTabEmptyState) -> String {
        switch emptyState {
        case .noneSelected: "No devices selected"
        case .noneFound: "No devices found"
        }
    }

    /// `nil` for a state that is shown as Home Assistant sends it. `not_home` is "Away".
    public static func key(for state: HomeAssistantStateValue) -> String? {
        switch state {
        case .on: "Home Assistant State On"
        case .off: "Home Assistant State Off"
        case .unavailable: "Unavailable"
        case .unknown: "Home Assistant State Unknown"
        case let .other(value):
            switch value {
            case "open": "Home Assistant State Open"
            case "closed": "Home Assistant State Closed"
            case "locked": "Home Assistant State Locked"
            case "unlocked": "Home Assistant State Unlocked"
            case "home": "Home Assistant State Home"
            case "not_home": "Home Assistant State Away"
            default: nil
            }
        }
    }
}
