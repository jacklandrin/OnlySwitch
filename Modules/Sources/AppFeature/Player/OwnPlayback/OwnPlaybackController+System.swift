import AppKit
import Foundation

/// Helper lifecycle and system hooks: starting the helper, relaying its events, volume changes and wake.
extension OwnPlaybackController {
    func registerSystemObservers() {
        systemObservers.append(NotificationCenter.default.addObserver(
            forName: .volumeChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let volume = note.userInfo?["newValue"] as? Float else { return }
            MainActor.assumeIsolated { self?.setVolume(volume) }
        })
        systemObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dispatch(.systemDidWake) }
        })
    }

    /// Returns true when the helper is running, starting it (and wiring its callbacks) when needed.
    func startHelper() -> Bool {
        transport.start(
            onEvent: { [weak self] event in self?.receive(event) },
            onTerminate: { [weak self] in self?.dispatch(.helperTerminated) }
        )
    }

    private func receive(_ event: PlaybackHelperEvent) {
        guard isCurrent(event.playbackID) else { return }
        if let frame = event.spectrum, frame.isValid { deliver(frame) }
        let summary = PlaybackHelperEventSummary(event)
        // Spectrum-only events (about 24 per second) bypass the state machine.
        guard summary.carriesState else { return }
        dispatch(.helperEvent(summary))
    }
}
