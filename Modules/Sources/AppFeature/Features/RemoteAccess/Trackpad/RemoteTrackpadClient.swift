import Foundation
import RemoteCore

struct RemoteTrackpadClient: Sendable {
    /// Returns the current grant; when `prompt` is true and untrusted, shows the system prompt at most once per app run.
    var status: @Sendable (_ prompt: Bool) async -> RemoteTrackpadStatus
    /// Posts a sanitized batch for one peer session. Returns false if Accessibility is not granted (nothing posted).
    var perform: @Sendable (_ sessionID: UUID, _ events: [RemoteTrackpadEvent]) async -> Bool
    /// Releases buttons still held by that session and forgets its state.
    var endSession: @Sendable (_ sessionID: UUID) async -> Void

    static let unavailable = Self(
        status: { _ in .init(accessibilityGranted: false) },
        perform: { _, _ in false },
        endSession: { _ in }
    )

    static var live: Self {
        Self(
            status: { prompt in
                .init(accessibilityGranted: RemoteTrackpadAccessibility.isTrusted(prompt: prompt))
            },
            perform: { sessionID, events in
                guard RemoteTrackpadAccessibility.isTrusted(prompt: false) else { return false }
                await RemoteTrackpadEventPoster.shared.post(
                    RemoteTrackpadLimits.sanitized(events),
                    sessionID: sessionID
                )
                return true
            },
            endSession: { sessionID in
                await RemoteTrackpadEventPoster.shared.endSession(sessionID)
            }
        )
    }
}
