import AppKit
import Combine
import Dependencies
import OnlyAgent
import Sharing

/// Tells when something a continuous conversation depends on may have changed: the settings, which hold hosts and
/// consents, the selected model and VoiceOver.
enum ScreenGuideSettingsChanges {
    static func stream() -> AsyncStream<Void> {
        // Settings change often and from any thread. One look after the latest change is enough.
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let settings = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: nil
            ) { _ in continuation.yield() }
            let voiceOver = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { _, _ in continuation.yield() }
            @Shared(.currentAIModel) var current
            // It begins with the model there is now, which is no change.
            let model = $current.publisher.dropFirst().sink { _ in continuation.yield() }
            let observers = UncheckedSendable((settings, voiceOver, model))
            continuation.onTermination = { _ in
                let (settings, voiceOver, model) = observers.value
                NotificationCenter.default.removeObserver(settings)
                voiceOver.invalidate()
                model.cancel()
            }
        }
    }
}
