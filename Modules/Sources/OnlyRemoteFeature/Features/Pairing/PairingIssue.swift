import Foundation

enum PairingIssue: Error, Equatable, Sendable {
    case cameraUnavailable
    case invalidInvitation
    case selectedMacUnavailable
    case identityMismatch
    case invalidCode
    case expired
    case rateLimited
    case revoked
    case upgradeRequired
    case connectionFailed

    var message: LocalizedStringResource {
        switch self {
        case .cameraUnavailable: "Camera unavailable."
        case .invalidInvitation: "Invalid pairing QR code."
        case .selectedMacUnavailable: "The selected Mac is no longer available."
        case .identityMismatch: "The paired Mac did not match the selected Mac."
        case .invalidCode: "The pairing code is invalid."
        case .expired: "The pairing code expired."
        case .rateLimited: "Too many pairing attempts."
        case .revoked: "This device was revoked by the Mac."
        case .upgradeRequired: "OnlySwitch must be updated before pairing."
        case .connectionFailed: "The Mac could not be reached."
        }
    }

    var helpText: LocalizedStringResource {
        switch self {
        case .selectedMacUnavailable: "Wait for the Mac to reappear, then select it again."
        case .identityMismatch: "Start a new pairing session and verify that you selected the Mac showing the code."
        case .invalidCode: "Check the 12-character code shown in OnlySwitch on your Mac and try again."
        case .invalidInvitation, .cameraUnavailable: "Scan the QR code on your Mac or enter the pairing code."
        case .expired: "Start a new pairing session in OnlySwitch on your Mac and enter its new code."
        case .rateLimited: "Wait a moment, start a new pairing session on the Mac, and try again."
        case .revoked: "Remove this device from OnlySwitch on the Mac, then start a new pairing session."
        case .upgradeRequired: "Install a compatible OnlySwitch version on the Mac or update this app."
        case .connectionFailed: "OnlyRemote tries the local network first, then Tailscale. Connect both devices to Tailscale for remote access."
        }
    }
}
