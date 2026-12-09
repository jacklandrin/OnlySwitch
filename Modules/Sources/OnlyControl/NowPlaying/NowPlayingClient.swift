import ComposableArchitecture

public struct NowPlayingClient: Sendable {
    /// Must never launch a player or show the Automation prompt.
    public var snapshot: @MainActor @Sendable (OnlyControlMediaSource) async -> NowPlayingSnapshot
    public var perform: @MainActor @Sendable (NowPlayingCommand, OnlyControlMediaSource) async -> Void
    /// User-initiated only: may show the system Automation prompt, so it must run off the main actor.
    public var requestAccess: @Sendable (OnlyControlMediaSource) async -> NowPlayingAccess
    public var openApp: @MainActor @Sendable (OnlyControlMediaSource) -> Void
    public var openAutomationSettings: @MainActor @Sendable () -> Void

    public init(
        snapshot: @escaping @MainActor @Sendable (OnlyControlMediaSource) async -> NowPlayingSnapshot = {
            .idle($0, access: .unavailable)
        },
        perform: @escaping @MainActor @Sendable (NowPlayingCommand, OnlyControlMediaSource) async -> Void = { _, _ in },
        requestAccess: @escaping @Sendable (OnlyControlMediaSource) async -> NowPlayingAccess = { _ in .unavailable },
        openApp: @escaping @MainActor @Sendable (OnlyControlMediaSource) -> Void = { _ in },
        openAutomationSettings: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.snapshot = snapshot
        self.perform = perform
        self.requestAccess = requestAccess
        self.openApp = openApp
        self.openAutomationSettings = openAutomationSettings
    }
}

extension NowPlayingClient: DependencyKey {
    /// `AppFeature` injects the live client.
    public static let liveValue = Self()
    public static let testValue = Self()
}

public extension DependencyValues {
    var nowPlaying: NowPlayingClient {
        get { self[NowPlayingClient.self] }
        set { self[NowPlayingClient.self] = newValue }
    }
}
