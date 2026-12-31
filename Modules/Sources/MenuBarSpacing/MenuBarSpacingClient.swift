import Dependencies
import Foundation

/// The app injects the preference, accessibility and process effects; this module never performs them.
public struct MenuBarSpacingClient: Sendable {
    public var load: @Sendable () async -> MenuBarSpacingValue
    public var save: @Sendable (Int) async throws -> MenuBarSpacingValue
    public var scan: @Sendable () async -> MenuBarSpacingOwners
    public var apply: @Sendable ([String]) async -> AsyncStream<MenuBarSpacingReport>
    public var relaunchOwnApp: @Sendable () async -> Bool
    public var openPermissionSettings: @Sendable () async -> Void
    /// Whether a reset would remove a stored value.
    public var hasStoredOverride: @Sendable () async -> Bool
    /// Opens an app that a run could not reopen.
    public var reopen: @Sendable (String) async -> Bool

    public init(
        load: @escaping @Sendable () async -> MenuBarSpacingValue,
        save: @escaping @Sendable (Int) async throws -> MenuBarSpacingValue,
        scan: @escaping @Sendable () async -> MenuBarSpacingOwners,
        apply: @escaping @Sendable ([String]) async -> AsyncStream<MenuBarSpacingReport>,
        relaunchOwnApp: @escaping @Sendable () async -> Bool,
        openPermissionSettings: @escaping @Sendable () async -> Void,
        hasStoredOverride: @escaping @Sendable () async -> Bool = { false },
        reopen: @escaping @Sendable (String) async -> Bool = { _ in false }
    ) {
        self.load = load
        self.save = save
        self.scan = scan
        self.apply = apply
        self.relaunchOwnApp = relaunchOwnApp
        self.openPermissionSettings = openPermissionSettings
        self.hasStoredOverride = hasStoredOverride
        self.reopen = reopen
    }
}

extension MenuBarSpacingClient: DependencyKey {
    private struct Unavailable: Error {}

    private static func inert(
        save: @escaping @Sendable (Int) async throws -> MenuBarSpacingValue
    ) -> Self {
        Self(
            load: { .init(spacing: MenuBarSpacingLimits.defaultValue, ownAppIsPending: false) },
            save: save,
            scan: { .init() },
            apply: { _ in AsyncStream { $0.finish() } },
            relaunchOwnApp: { false },
            openPermissionSettings: {}
        )
    }

    public static let liveValue = inert(save: { _ in throw Unavailable() })
    public static let testValue = inert(save: { .init(spacing: $0, ownAppIsPending: false) })
}

public extension DependencyValues {
    var menuBarSpacingClient: MenuBarSpacingClient {
        get { self[MenuBarSpacingClient.self] }
        set { self[MenuBarSpacingClient.self] = newValue }
    }
}
