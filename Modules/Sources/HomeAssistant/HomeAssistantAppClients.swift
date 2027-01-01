import Dependencies
import Foundation

// What needs the app. The live values here do nothing; the app supplies the real ones.

/// The access token, bound to the origin it was saved for.
public struct HomeAssistantCredentialClient: Sendable {
    public var token: @Sendable (_ origin: String) async throws -> String?
    /// Replaces the tokens of all other origins.
    public var save: @Sendable (_ token: String, _ origin: String) async throws -> Void
    public var deleteAll: @Sendable () async throws -> Void

    public init(
        token: @escaping @Sendable (_ origin: String) async throws -> String?,
        save: @escaping @Sendable (_ token: String, _ origin: String) async throws -> Void,
        deleteAll: @escaping @Sendable () async throws -> Void
    ) {
        self.token = token
        self.save = save
        self.deleteAll = deleteAll
    }
}

extension HomeAssistantCredentialClient: DependencyKey {
    public static let liveValue = Self(token: { _ in nil }, save: { _, _ in }, deleteAll: {})
    public static let testValue = Self(
        token: unimplemented("HomeAssistantCredentialClient.token", placeholder: nil),
        save: unimplemented("HomeAssistantCredentialClient.save"),
        deleteAll: unimplemented("HomeAssistantCredentialClient.deleteAll")
    )
}

/// The stored preferences.
public struct HomeAssistantSettingsClient: Sendable {
    public var serverOrigin: @Sendable () -> String?
    public var setServerOrigin: @Sendable (String?) -> Void
    public var showsHidden: @Sendable () -> Bool
    public var setShowsHidden: @Sendable (Bool) -> Void
    /// The entities the tab shows.
    public var selectedEntities: @Sendable () -> Set<HomeAssistantEntityID>
    public var setSelectedEntities: @Sendable (Set<HomeAssistantEntityID>) -> Void

    public init(
        serverOrigin: @escaping @Sendable () -> String?,
        setServerOrigin: @escaping @Sendable (String?) -> Void,
        showsHidden: @escaping @Sendable () -> Bool,
        setShowsHidden: @escaping @Sendable (Bool) -> Void,
        selectedEntities: @escaping @Sendable () -> Set<HomeAssistantEntityID>,
        setSelectedEntities: @escaping @Sendable (Set<HomeAssistantEntityID>) -> Void
    ) {
        self.serverOrigin = serverOrigin
        self.setServerOrigin = setServerOrigin
        self.showsHidden = showsHidden
        self.setShowsHidden = setShowsHidden
        self.selectedEntities = selectedEntities
        self.setSelectedEntities = setSelectedEntities
    }
}

extension HomeAssistantSettingsClient: DependencyKey {
    public static let liveValue = Self(
        serverOrigin: { nil },
        setServerOrigin: { _ in },
        showsHidden: { false },
        setShowsHidden: { _ in },
        selectedEntities: { [] },
        setSelectedEntities: { _ in }
    )
    public static let testValue = Self(
        serverOrigin: unimplemented("HomeAssistantSettingsClient.serverOrigin", placeholder: nil),
        setServerOrigin: unimplemented("HomeAssistantSettingsClient.setServerOrigin"),
        showsHidden: unimplemented("HomeAssistantSettingsClient.showsHidden", placeholder: false),
        setShowsHidden: unimplemented("HomeAssistantSettingsClient.setShowsHidden"),
        selectedEntities: unimplemented("HomeAssistantSettingsClient.selectedEntities", placeholder: []),
        setSelectedEntities: unimplemented("HomeAssistantSettingsClient.setSelectedEntities")
    )
}

/// Moments at which a reconnect is worth trying.
public struct HomeAssistantSystemEventsClient: Sendable {
    public enum Event: Equatable, Sendable { case didWake, networkAvailable }

    public var events: @Sendable () -> AsyncStream<Event>

    public init(events: @escaping @Sendable () -> AsyncStream<Event>) {
        self.events = events
    }
}

extension HomeAssistantSystemEventsClient: DependencyKey {
    public static let liveValue = Self(events: { AsyncStream { $0.finish() } })
    public static let testValue = Self(
        events: unimplemented("HomeAssistantSystemEventsClient.events", placeholder: AsyncStream { $0.finish() })
    )
}

public extension DependencyValues {
    var homeAssistantCredentialClient: HomeAssistantCredentialClient {
        get { self[HomeAssistantCredentialClient.self] }
        set { self[HomeAssistantCredentialClient.self] = newValue }
    }

    var homeAssistantSettingsClient: HomeAssistantSettingsClient {
        get { self[HomeAssistantSettingsClient.self] }
        set { self[HomeAssistantSettingsClient.self] = newValue }
    }

    var homeAssistantSystemEventsClient: HomeAssistantSystemEventsClient {
        get { self[HomeAssistantSystemEventsClient.self] }
        set { self[HomeAssistantSystemEventsClient.self] = newValue }
    }
}
