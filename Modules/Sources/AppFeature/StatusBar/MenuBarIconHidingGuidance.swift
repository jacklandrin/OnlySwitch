//
//  MenuBarIconHidingGuidance.swift
//  OnlySwitch
//

import Foundation

/// The System Settings pane that grants the permission needed to read the menu bar.
/// macOS 27.3 moved it from "Accessibility" to "System & App Protection Override".
enum AccessibilityPermissionPane: Equatable, Sendable {
    case accessibility
    case protectionOverride

    static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!

    static var current: Self {
        Self(version: ProcessInfo.processInfo.operatingSystemVersion)
    }

    init(version: OperatingSystemVersion) {
        let isProtectionOverride = (version.majorVersion, version.minorVersion) >= (27, 3)
        self = isProtectionOverride ? .protectionOverride : .accessibility
    }

    var requirementKey: String {
        switch self {
        case .accessibility:
            "On macOS 27, hiding icons requires Accessibility permission and may be unavailable after a macOS update."
        case .protectionOverride:
            "On macOS 27.3 and later, hiding icons requires System & App Protection Override permission and may be unavailable after a macOS update."
        }
    }

    var retryKey: String {
        switch self {
        case .accessibility:
            "Allow Accessibility access and try again."
        case .protectionOverride:
            "Allow OnlySwitch in System Settings > Privacy & Security > System & App Protection Override, then try again."
        }
    }

    var secondRowKey: String {
        switch self {
        case .accessibility:
            "Second Row uses Accessibility to find and open menu bar icons."
        case .protectionOverride:
            "Second Row uses System & App Protection Override to find and open menu bar icons."
        }
    }
}

extension MenuBarIconHidingError {
    func messageKey(pane: AccessibilityPermissionPane) -> String {
        switch self {
        case .invalidMarkerPosition:
            "Make sure the arrow-pointing icon is visible and to the left of the App icon on the same display, then try again."
        case .accessibilityDenied:
            pane.retryKey
        case .nativeAPIUnavailable:
            "The macOS feature OnlySwitch uses to hide icons is unavailable. A macOS update may have changed it."
        case .nativeOperationFailed:
            switch pane {
            case .accessibility:
                "macOS did not let OnlySwitch read or change the menu bar. Check its Accessibility permission and try again."
            case .protectionOverride:
                "macOS did not let OnlySwitch read or change the menu bar. In System Settings > Privacy & Security > System & App Protection Override, allow OnlySwitch to control your entire Mac and all apps."
            }
        }
    }

    var canFixInSettings: Bool {
        switch self {
        case .accessibilityDenied, .nativeOperationFailed: true
        case .invalidMarkerPosition, .nativeAPIUnavailable: false
        }
    }
}
