import Dependencies
import Foundation

public struct HomeAssistantClient: Sendable {
    /// Runs until the stream is cancelled. A new call replaces the connection before it.
    public var connect: @Sendable (HomeAssistantServer, _ generation: UInt64) -> AsyncStream<HomeAssistantUpdate>
    /// Throws `HomeAssistantCommandError`.
    public var perform: @Sendable (HomeAssistantServiceCall, _ generation: UInt64) async throws -> Void
    public var refresh: @Sendable () async -> Void
    public var retryNow: @Sendable () async -> Void
    /// Connects, authenticates and closes. Throws `HomeAssistantVerificationError`.
    public var verify: @Sendable (HomeAssistantServer, _ token: String) async throws -> Void

    public init(
        connect: @escaping @Sendable (HomeAssistantServer, _ generation: UInt64) -> AsyncStream<HomeAssistantUpdate>,
        perform: @escaping @Sendable (HomeAssistantServiceCall, _ generation: UInt64) async throws -> Void,
        refresh: @escaping @Sendable () async -> Void,
        retryNow: @escaping @Sendable () async -> Void,
        verify: @escaping @Sendable (HomeAssistantServer, _ token: String) async throws -> Void
    ) {
        self.connect = connect
        self.perform = perform
        self.refresh = refresh
        self.retryNow = retryNow
        self.verify = verify
    }

    /// A client with one connection of its own. The app passes its Keychain and wake events.
    public static func live(
        credentials: HomeAssistantCredentialClient,
        systemEvents: HomeAssistantSystemEventsClient
    ) -> Self {
        let connection = HomeAssistantConnection(environment: .init(
            makeSocket: { HomeAssistantURLSessionSocket(url: $0) },
            token: { try await credentials.token($0) },
            systemEvents: systemEvents,
            clock: ContinuousClock(),
            jitter: { Double.random(in: -1...1) }
        ))
        return Self(
            connect: { connection.connect(to: $0, generation: $1) },
            perform: { try await connection.perform($0, generation: $1) },
            refresh: { await connection.refresh() },
            retryNow: { await connection.retryNow() },
            verify: { try await connection.verify($0, token: $1) }
        )
    }
}

extension HomeAssistantClient: DependencyKey {
    /// Without a token and system events. The app overrides it with `live(credentials:systemEvents:)`.
    public static let liveValue = Self.live(credentials: .liveValue, systemEvents: .liveValue)
    public static let testValue = Self(
        connect: unimplemented("HomeAssistantClient.connect", placeholder: AsyncStream { $0.finish() }),
        perform: unimplemented("HomeAssistantClient.perform"),
        refresh: unimplemented("HomeAssistantClient.refresh"),
        retryNow: unimplemented("HomeAssistantClient.retryNow"),
        verify: unimplemented("HomeAssistantClient.verify")
    )
}

public extension DependencyValues {
    var homeAssistantClient: HomeAssistantClient {
        get { self[HomeAssistantClient.self] }
        set { self[HomeAssistantClient.self] = newValue }
    }
}
