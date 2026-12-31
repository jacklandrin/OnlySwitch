import ComposableArchitecture
import Foundation

extension RemoteMenuBarSpacingFeature {
    /// The Mac does not say which command a snapshot answers. It does report `isUpdatingApps` from the
    /// reply that accepts a command until it has judged the apps, over one ordered connection. So only a
    /// finished snapshot that follows an updating one is an answer; a finished one that was already on
    /// its way when the request left is not.
    enum AppList: Equatable, Sendable {
        /// The list can be chosen from.
        case current
        /// Asked; the Mac has not been seen working on it.
        case requested
        case updating
        /// No answer in time. A late one is still taken if the Mac was seen working.
        case unanswered(sawUpdate: Bool)
    }

    /// The value whose send has started. An effect writes it, so releasing the slider does not send it
    /// again; it is not part of what makes two states equal.
    struct SentSpacing: Equatable, Sendable {
        let value = LockIsolated<Int?>(nil)
        static func == (_: Self, _: Self) -> Bool { true }
    }
}

extension RemoteMenuBarSpacingFeature.State {
    /// Forgets everything that belongs to one connection.
    mutating func clearLiveData() {
        isStreamRequested = false
        isStreaming = false
        snapshot = nil
        draftSpacing = nil
        isDragging = false
        availabilityMessage = nil
        commandError = nil
        sentSpacing.value.setValue(nil)
        awaitsRun = false
        closeConfirmation()
    }
}
