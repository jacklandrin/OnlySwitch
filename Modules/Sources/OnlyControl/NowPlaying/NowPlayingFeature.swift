import ComposableArchitecture
import Foundation

@Reducer
public struct NowPlayingFeature {
    public static let pollInterval: Duration = .seconds(2)

    @ObservableState
    public struct State: Equatable {
        public var activeSources: Set<OnlyControlMediaSource>
        public var snapshots: [OnlyControlMediaSource: NowPlayingSnapshot]
        public var requestingAccess: Set<OnlyControlMediaSource>

        public init(
            activeSources: Set<OnlyControlMediaSource> = [],
            snapshots: [OnlyControlMediaSource: NowPlayingSnapshot] = [:],
            requestingAccess: Set<OnlyControlMediaSource> = []
        ) {
            self.activeSources = activeSources
            self.snapshots = snapshots
            self.requestingAccess = requestingAccess
        }
    }

    public enum Action: Equatable {
        case setActiveSources(Set<OnlyControlMediaSource>)
        case refresh
        case snapshotsLoaded([NowPlayingSnapshot])
        case commandTapped(NowPlayingCommand, OnlyControlMediaSource)
        case grantAccessTapped(OnlyControlMediaSource)
        case accessResolved(OnlyControlMediaSource, NowPlayingAccess)
        case openAppTapped(OnlyControlMediaSource)
        case openAutomationSettingsTapped
    }

    private enum CancelID { case polling }

    @Dependency(\.nowPlaying) private var client
    @Dependency(\.continuousClock) private var clock

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case let .setActiveSources(sources):
                guard sources != state.activeSources else { return .none }
                state.activeSources = sources
                guard !sources.isEmpty else { return .cancel(id: CancelID.polling) }
                let ordered = OnlyControlMediaSource.allCases.filter(sources.contains)
                return .run { [client, clock] send in
                    await send(.snapshotsLoaded(await Self.load(ordered, client)))
                    while true {
                        try await clock.sleep(for: Self.pollInterval)
                        await send(.snapshotsLoaded(await Self.load(ordered, client)))
                    }
                }
                .cancellable(id: CancelID.polling, cancelInFlight: true)

            case .refresh:
                let ordered = OnlyControlMediaSource.allCases.filter(state.activeSources.contains)
                guard !ordered.isEmpty else { return .none }
                return .run { [client] send in
                    await send(.snapshotsLoaded(await Self.load(ordered, client)))
                }

            case let .snapshotsLoaded(snapshots):
                for snapshot in snapshots { state.snapshots[snapshot.source] = snapshot }
                return .none

            case let .commandTapped(command, source):
                guard state.snapshots[source]?.commands.contains(command) == true else { return .none }
                if command == .playPause { state.snapshots[source]?.isPlaying.toggle() }
                return .run { [client] send in
                    await client.perform(command, source)
                    await send(.refresh)
                }

            case let .grantAccessTapped(source):
                guard source.requiresAutomation, !state.requestingAccess.contains(source) else { return .none }
                state.requestingAccess.insert(source)
                return .run { [client] send in
                    await send(.accessResolved(source, await client.requestAccess(source)))
                }

            case let .accessResolved(source, access):
                state.requestingAccess.remove(source)
                state.snapshots[source]?.access = access
                return .send(.refresh)

            case let .openAppTapped(source):
                return .run { [client] _ in await client.openApp(source) }

            case .openAutomationSettingsTapped:
                return .run { [client] _ in await client.openAutomationSettings() }
            }
        }
    }

    private static func load(_ sources: [OnlyControlMediaSource], _ client: NowPlayingClient) async -> [NowPlayingSnapshot] {
        var result: [NowPlayingSnapshot] = []
        for source in sources { result.append(await client.snapshot(source)) }
        return result
    }
}
