import HomeAssistant
import RemoteCore

/// How the newest call of an entity went.
struct RemoteHomeAssistantCommandOutcome: Equatable, Sendable {
    /// `nil` for a success.
    let failure: RemoteHomeAssistantCommandResult.Failure?
}

/// Follows the session until an entity has no running and no waiting call, and says how the newest one went.
struct RemoteHomeAssistantCommandWatch {
    let id: HomeAssistantEntityID
    /// Of the session when the command was submitted.
    let generation: UInt64
    private var wasWaiting = false
    /// Why the session gave up a waiting wish without sending it.
    private var dropped: RemoteHomeAssistantCommandResult.Failure?

    init(id: HomeAssistantEntityID, generation: UInt64) {
        self.id = id
        self.generation = generation
    }

    /// `nil` while a call runs or waits.
    mutating func outcome(in state: HomeAssistantFeature.State) -> RemoteHomeAssistantCommandOutcome? {
        // The session forgets its calls with a new connection or server, and when it closes the connection.
        guard state.generation == generation, state.phase != .idle else { return .init(failure: .unconfirmed) }
        let isRunning = state.inFlight.contains(id)
        let isWaiting = state.hasWaitingCommand(id)
        if wasWaiting, !isWaiting {
            if state.phase != .connected {
                dropped = .notConnected
            } else if state.home.entities[id] == nil {
                dropped = .notFound
            } else if !isRunning {
                // Its turn came when the entity could not be operated.
                dropped = .unavailable
            }
        }
        // A wish that came after the one that was given up counts instead.
        if isWaiting { dropped = nil }
        wasWaiting = isWaiting
        guard !isRunning, !isWaiting else { return nil }
        // A wish that was given up is newer than the call whose error the session still has.
        return .init(failure: dropped ?? state.errors[id].map(RemoteHomeAssistantCommandResult.Failure.init))
    }
}

extension RemoteHomeAssistantCommandResult.Failure {
    /// Only the category. The text of Home Assistant stays on the Mac.
    init(_ error: HomeAssistantCommandError) {
        switch error {
        case .notSupported, .invalidValue: self = .notSupported
        case .unavailable: self = .unavailable
        case .notConnected: self = .notConnected
        case .unconfirmed: self = .unconfirmed
        case .rejected: self = .rejected
        }
    }
}
