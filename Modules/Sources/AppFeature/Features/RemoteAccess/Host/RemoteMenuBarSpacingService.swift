import Foundation
import RemoteCore

/// Menu bar spacing effects a remote session may perform.
struct RemoteMenuBarSpacingService: Sendable {
    /// The id registers the session as a viewer until its stream ends.
    var snapshots: @Sendable (_ hostID: UUID) -> AsyncStream<RemoteMenuBarSpacingSnapshot>
    var perform: @Sendable (RemoteMenuBarSpacingCommand) async throws -> RemoteMenuBarSpacingSnapshot

    static let live = Self(
        snapshots: { hostID in
            AsyncStream { continuation in
                let task = Task { @MainActor in
                    for await snapshot in RemoteMenuBarSpacingProvider.shared.snapshots(hostID: hostID) {
                        continuation.yield(snapshot)
                    }
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        },
        perform: { command in
            try await MainActor.run { try RemoteMenuBarSpacingProvider.shared.perform(command) }
        }
    )

    static let unavailable = Self(
        snapshots: { _ in AsyncStream { $0.finish() } },
        perform: { _ in
            throw RemoteProtocolError(code: .actionNotSupported, message: "Menu bar spacing is unavailable")
        }
    )
}
