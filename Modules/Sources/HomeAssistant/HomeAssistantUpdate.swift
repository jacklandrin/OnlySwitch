import Foundation

public enum HomeAssistantFailure: Error, Equatable, Sendable {
    case unreachable, certificate, notHomeAssistant, messageTooLarge, protocolError
    /// The stored token could not be read. Only the user starts the next attempt.
    case credentialUnavailable
}

public enum HomeAssistantPhase: Equatable, Sendable {
    case notConfigured, needsToken, idle, connecting, authenticating, loading, connected
    /// `attempt` starts at 1 and selects the delay of the backoff.
    case waiting(attempt: Int, HomeAssistantFailure)
    case authenticationFailed
    case failed(HomeAssistantFailure)
}

public struct HomeAssistantUpdate: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case phase(HomeAssistantPhase)
        case registry(HomeAssistantRegistry)
        /// All entities, once per connection and not batched. Empty for an empty installation.
        case replaced([HomeAssistantEntity])
        /// The changes of 250 ms, with at most one entry per entity. Entities whose name or place
        /// changed with a newer registry are reported here too.
        case changed([HomeAssistantEntity], removed: [HomeAssistantEntityID])
    }

    public let generation: UInt64
    public let event: Event

    public init(generation: UInt64, event: Event) {
        self.generation = generation
        self.event = event
    }
}

/// Why an address and token could not be verified.
public enum HomeAssistantVerificationError: Error, Equatable, Sendable {
    case tokenRejected
    case failed(HomeAssistantFailure)
}
