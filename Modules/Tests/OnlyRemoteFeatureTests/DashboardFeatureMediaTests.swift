import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

private actor SentRequests {
    private(set) var values: [RemoteActionRequest] = []
    func record(_ invocation: RemoteActionInvocation) -> RemoteActionResult {
        values.append(invocation.request)
        return .init(requestID: invocation.request.requestID, result: .success(nil))
    }
}

@MainActor
struct DashboardFeatureMediaTests {
    private let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000901")!
    private let mac = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000902")!, displayName: "Studio",
                                lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)

    private func media(commands: Set<RemoteMediaCommand>, artwork: RemoteMediaArtwork? = nil) -> RemoteMediaStatus {
        .init(title: "Song", subtitle: "Artist", isPlaying: true, commands: commands, access: .granted, artwork: artwork)
    }

    private func status(_ id: RemoteControlID, isOn: Bool, revision: UInt64, media: RemoteMediaStatus?) -> RemoteControlStatus {
        .init(id: id, isAvailable: true, unavailableReason: nil, isOn: isOn, secondaryInformation: nil,
              isProcessing: false, revision: revision, updatedAt: .init(timeIntervalSince1970: TimeInterval(revision)), media: media)
    }

    private func state(_ id: RemoteControlID, behavior: RemoteControlDescriptor.Behavior = .player,
                       status: RemoteControlStatus) -> DashboardFeature.State {
        let descriptor = RemoteControlDescriptor(id: id, title: "Player", behavior: behavior, icon: .systemSymbol("radio"),
                                                 isAvailable: true, unavailableReason: nil, isDestructive: false,
                                                 supportsStatus: true, supportsSecondaryInformation: true)
        var state = DashboardFeature.State(pairedMacs: [mac], selectedMacID: mac.id, descriptors: [descriptor],
                                           statuses: [id: .init(value: status, isStale: false)],
                                           orderedSelectedIDs: [id], connectionState: .authenticated)
        state.activeSessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000903")!
        state.liveStatusControlIDs = [id]
        return state
    }

    private func makeStore(_ state: DashboardFeature.State, sent: SentRequests) -> TestStoreOf<DashboardFeature> {
        TestStore(initialState: state) { DashboardFeature() } withDependencies: {
            $0.uuid = UUIDGenerator { requestID }
            $0.remoteConnection.send = { await sent.record($0) }
        }
    }

    @Test func advertisedCommandIsSentAsMediaAction() async {
        let sent = SentRequests()
        let store = makeStore(state(.spotifyPlayer, status: status(.spotifyPlayer, isOn: true, revision: 2,
                                                                media: media(commands: [.playPause, .next]))), sent: sent)
        await store.send(.mediaCommandTapped(.spotifyPlayer, .next)) {
            $0.requestsInFlight = [.spotifyPlayer]
            $0.requestIDs = [.spotifyPlayer: requestID]
        }
        await store.receive(.actionResponse(.spotifyPlayer, requestID, .success(.init(requestID: requestID, result: .success(nil))))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
        }
        #expect(await sent.values.map(\.action) == [.media(.next)])
    }

    @Test func unadvertisedCommandDoesNothing() async {
        let sent = SentRequests()
        let store = makeStore(state(.appleMusicPlayer, status: status(.appleMusicPlayer, isOn: true, revision: 2,
                                                                   media: media(commands: [.playPause, .next]))), sent: sent)
        await store.send(.mediaCommandTapped(.appleMusicPlayer, .previous))
        #expect(await sent.values.isEmpty)
    }

    @Test func olderMacFallsBackToTheExistingPlayToggle() async {
        let sent = SentRequests()
        let store = makeStore(state(.radioPlayer, status: status(.radioPlayer, isOn: false, revision: 2, media: nil)), sent: sent)
        await store.send(.mediaCommandTapped(.radioPlayer, .next))   // no skip on an old Mac
        await store.send(.mediaCommandTapped(.radioPlayer, .playPause)) {
            $0.requestsInFlight = [.radioPlayer]
            $0.requestIDs = [.radioPlayer: requestID]
        }
        await store.receive(.actionResponse(.radioPlayer, requestID, .success(.init(requestID: requestID, result: .success(nil))))) {
            $0.requestsInFlight = []
            $0.requestIDs = [:]
        }
        #expect(await sent.values.map(\.action) == [.setState(true)])
    }

    @Test func nonMediaOrUnoperableControlsIgnoreMediaCommands() async {
        let sent = SentRequests()
        let darkMode = RemoteControlID(kind: .builtIn, value: "2")
        let switchStore = makeStore(state(darkMode, behavior: .switch, status: status(darkMode, isOn: false, revision: 2, media: nil)), sent: sent)
        await switchStore.send(.mediaCommandTapped(darkMode, .playPause))

        var stale = state(.radioPlayer, status: status(.radioPlayer, isOn: false, revision: 2, media: media(commands: [.playPause])))
        stale.statuses[.radioPlayer]?.isStale = true
        await makeStore(stale, sent: sent).send(.mediaCommandTapped(.radioPlayer, .playPause))

        var offline = state(.radioPlayer, status: status(.radioPlayer, isOn: false, revision: 2, media: media(commands: [.playPause])))
        offline.connectionState = .offline(nil)
        await makeStore(offline, sent: sent).send(.mediaCommandTapped(.radioPlayer, .playPause))
        #expect(await sent.values.isEmpty)
    }

    @Test func pushedStatusWithoutArtworkBytesKeepsTheSessionsLastBytes() async {
        let full = status(.radioPlayer, isOn: true, revision: 2,
                          media: media(commands: [.playPause], artwork: .init(digest: "d", data: Data([4, 2]))))
        let store = TestStore(initialState: state(.radioPlayer, status: full)) { DashboardFeature() }
        let digestOnly = status(.radioPlayer, isOn: false, revision: 3,
                                media: media(commands: [.playPause], artwork: .init(digest: "d", data: nil)))
        await store.send(.connectionEvent(.status(mac.id, digestOnly))) {
            $0.statuses[.radioPlayer] = .init(value: digestOnly.restoringArtwork(from: full), isStale: false)
        }
        #expect(store.state.statuses[.radioPlayer]?.value.media?.artwork?.data == Data([4, 2]))
        #expect(store.state.statuses[.radioPlayer]?.value.isOn == false)
    }
}
