import Foundation
import RemoteCore

/// What a remote session may do with Home Assistant. `peerID` is the id of the session.
struct RemoteHomeAssistantService: Sendable {
    /// Starts or replaces the subscription of a peer. Registers it once, however often this is called.
    var subscribe: @Sendable (_ peerID: UUID, RemoteHomeAssistantSubscription) async -> Void
    /// Does nothing for a peer without a subscription, so every way a session ends may call it.
    var unsubscribe: @Sendable (_ peerID: UUID) async -> Void
    /// Waits until there is something new. `nil` if the caller was cancelled or the peer is not subscribed.
    var nextSnapshot: @Sendable (_ peerID: UUID) async -> RemoteHomeAssistantSnapshot?
    /// Returns once the command is accepted or refused, without waiting for Home Assistant: awaiting this call keeps
    /// commands in order. The task has the one result and always ends.
    var submit: @Sendable (
        _ peerID: UUID, RemoteHomeAssistantCommand
    ) async -> Task<RemoteHomeAssistantCommandResult, Never>

    static let live = Self(provider: { .shared })

    static let unavailable = Self(
        subscribe: { _, _ in },
        unsubscribe: { _ in },
        nextSnapshot: { _ in nil },
        submit: { _, command in Task { .init(requestID: command.requestID, failure: .notConnected) } }
    )
}

extension RemoteHomeAssistantService {
    init(provider: @escaping @MainActor @Sendable () -> RemoteHomeAssistantProvider) {
        self.init(
            subscribe: { await provider().subscribe(peerID: $0, $1) },
            unsubscribe: { await provider().unsubscribe(peerID: $0) },
            nextSnapshot: { await provider().nextSnapshot(peerID: $0) },
            submit: { await provider().submit($1, peerID: $0) }
        )
    }
}
