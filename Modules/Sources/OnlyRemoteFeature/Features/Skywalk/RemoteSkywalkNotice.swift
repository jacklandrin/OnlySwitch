import Foundation
import RemoteCore

/// A short message above the button.
enum RemoteSkywalkNotice: Equatable, Sendable, CaseIterable {
    case tooShort, checkingPlus, offline, updateMac, unsupportedMac, notReady, busy, locked, noSpeech, interrupted, failed

    init(_ failure: RemoteSkywalkVoiceFailure) {
        self = switch failure {
        case .unsupported: .unsupportedMac
        case .notReady: .notReady
        case .busy: .busy
        case .locked: .locked
        case .noSpeech: .noSpeech
        case .interrupted: .interrupted
        case .failed: .failed
        }
    }

    init(_ error: RemoteProtocolError) {
        self = switch error.code {
        case .upgradeRequired, .actionNotSupported: .updateMac
        case .authenticationFailed: .offline
        default: .failed
        }
    }

    var message: LocalizedStringResource {
        switch self {
        case .tooShort: "Hold the button while you speak."
        case .checkingPlus: "Checking your subscription. Try again in a moment."
        case .offline: "Connect to your Mac to talk to Skywalk."
        case .updateMac: "Update OnlySwitch on your Mac to talk to Skywalk."
        case .unsupportedMac: "Skywalk needs macOS 26 or later on your Mac."
        case .notReady: "Finish setting up Skywalk on your Mac."
        case .busy: "Skywalk is busy on your Mac."
        case .locked: "Your Mac is locked or asleep."
        case .noSpeech: "Skywalk didn’t hear anything."
        case .interrupted: "Skywalk stopped listening."
        case .failed: "Couldn’t send your voice. Try again."
        }
    }
}
