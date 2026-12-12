import Foundation
import RemoteCore

struct ControlTilePresentation: Equatable, Sendable {
    enum VisualState: Equatable, Sendable {
        case on
        case off
        case ready
        case pending
        case stale
        case offline
        case unavailable
        case failed
    }

    let visualState: VisualState
    let lastKnownIsOn: Bool?
    let secondaryInformation: String?
    /// The running Pomodoro phase, only while the status is live; it replaces the Mac's raw `w-24:59` text.
    let pomodoro: RemotePomodoroCountdown?
    let unavailableReason: String?

    init(
        descriptor: RemoteControlDescriptor,
        status: DashboardFeature.TileStatus?,
        connectionState: DashboardFeature.ConnectionState,
        isRequestInFlight: Bool,
        actionFailure: String?
    ) {
        lastKnownIsOn = status?.value.isOn

        if descriptor.isAvailable == false {
            unavailableReason = descriptor.localizedUnavailableReason
                ?? String(localized: "Unavailable on this Mac")
        } else if status?.value.isAvailable == false {
            unavailableReason = status?.value.unavailableReason
                .map(descriptor.localizedUnavailableReason)
                ?? String(localized: "Unavailable on this Mac")
        } else {
            unavailableReason = nil
        }

        let isOffline: Bool
        switch connectionState {
        case .offline, .revoked:
            isOffline = true
        case .idle, .connecting, .authenticated:
            isOffline = false
        }

        let isPomodoro = descriptor.id == RemotePomodoroCountdown.controlID
        secondaryInformation = isPomodoro ? nil : status?.value.secondaryInformation

        if unavailableReason != nil {
            visualState = .unavailable
        } else if isRequestInFlight || status?.value.isProcessing == true {
            visualState = .pending
        } else if isOffline {
            visualState = .offline
        } else if status?.isStale == true || connectionState == .connecting {
            visualState = .stale
        } else if actionFailure != nil {
            visualState = .failed
        } else {
            switch descriptor.behavior {
            case .button:
                visualState = .ready
            case .switch, .player:
                visualState = lastKnownIsOn == true ? .on : .off
            }
        }

        // Working and failure feedback take precedence over the countdown, as they do over the On/Off badge.
        switch visualState {
        case .stale, .offline, .unavailable, .pending, .failed:
            pomodoro = nil
        case .on, .off, .ready:
            pomodoro = status.flatMap { RemotePomodoroCountdown(status: $0.value) }
        }
    }

    var accessibilityValue: String { accessibilityValue(at: .now) }

    func accessibilityValue(at date: Date) -> String {
        if let pomodoro {
            return pomodoro.accessibilityValue(at: date)
        }
        return switch visualState {
        case .on:
            String(localized: "On")
        case .off:
            String(localized: "Off")
        case .ready:
            String(localized: "Ready")
        case .pending:
            String(localized: "Working")
        case .stale:
            String(localized: "Offline, showing last known status")
        case .offline:
            String(localized: "Offline")
        case .unavailable:
            if let unavailableReason {
                String(localized: "Unavailable: \(unavailableReason)")
            } else {
                String(localized: "Unavailable on this Mac")
            }
        case .failed:
            String(localized: "Action Failed")
        }
    }

    var displaysActivityIndicator: Bool {
        visualState == .pending
    }
}
