import Foundation
import RemoteCore

/// What a placed slider shows, derived from the tab that owns it. Entitlement is deliberately not an
/// input: a slider with live data stays enabled for non-subscribers, so touching it reaches the owning
/// tab's Plus gate, which opens the paywall.
struct RemoteCustomizeSliderPresentation: Equatable, Sendable {
    enum Status: Equatable, Sendable { case ready, loading, notRunning, disconnected, unavailable }

    var title: String
    var symbol: String
    /// 0...100.
    var value: Double
    /// App volume only.
    var isMuted: Bool?
    var status: Status
    /// Shown and spoken instead of the percentage.
    var valueText: String?

    var isEnabled: Bool { status == .ready }

    static func volume(target: String, fallbackTitle: String?, state: RemoteSoundMixerFeature.State) -> Self {
        let isSystem = target == RemoteSoundMixerFeature.systemKey
        let title = isSystem ? String(localized: "System Volume") : (fallbackTitle ?? target)
        let symbol = isSystem ? "speaker.wave.2.fill" : "app.badge"
        let liveStatus: Status = state.canSendCommands ? .ready : .loading
        guard let snapshot = state.snapshot else {
            return .init(title: title, symbol: symbol, value: 0, isMuted: nil,
                         status: state.connectionState == .authenticated ? .loading : .unavailable)
        }
        guard snapshot.isEnabled else {
            return .init(title: title, symbol: symbol, value: 0, isMuted: nil, status: .unavailable)
        }
        if isSystem {
            return .init(title: title, symbol: symbol, value: state.volume(for: target) ?? snapshot.systemVolume,
                         isMuted: nil, status: snapshot.isSystemVolumeAvailable ? liveStatus : .unavailable)
        }
        guard let app = snapshot.apps.first(where: { $0.id == target }) else {
            return .init(title: title, symbol: symbol, value: 0, isMuted: nil, status: .notRunning)
        }
        return .init(title: app.name, symbol: symbol, value: state.volume(for: target) ?? app.volume,
                     isMuted: app.isMuted, status: liveStatus)
    }

    static func menuBarSpacing(state: RemoteMenuBarSpacingFeature.State) -> Self {
        let spacing = state.spacing
        let status: Status = state.availabilityMessage != nil ? .unavailable
            : state.canChange ? .ready
            : state.snapshot != nil || state.connectionState == .authenticated ? .loading : .unavailable
        return .init(
            title: String(localized: "Menu Bar Spacing"),
            symbol: "arrow.left.and.right.square",
            value: RemoteMenuBarSpacingFeature.sliderValue(for: spacing ?? 0),
            isMuted: nil,
            status: status,
            valueText: spacing.map { String(localized: "\($0) points") } ?? "—"
        )
    }

    static func brightness(displayID: UInt32, fallbackTitle: String?, state: RemoteBrightnessFeature.State) -> Self {
        let title = fallbackTitle ?? String(localized: "Brightness")
        guard let snapshot = state.snapshot else {
            return .init(title: title, symbol: "sun.max", value: 0, isMuted: nil,
                         status: state.connectionState == .authenticated ? .loading : .unavailable)
        }
        guard let display = snapshot.displays.first(where: { $0.id == displayID }) else {
            return .init(title: title, symbol: "display", value: 0, isMuted: nil, status: .disconnected)
        }
        let symbol = display.control == .native ? "laptopcomputer" : "display"
        let value = (state.level(for: displayID) ?? display.level) * 100
        guard display.control != .unavailable else {
            return .init(title: display.name, symbol: symbol, value: value, isMuted: nil, status: .unavailable)
        }
        return .init(title: display.name, symbol: symbol, value: value, isMuted: nil,
                     status: state.canSendCommands ? .ready : .loading)
    }
}
