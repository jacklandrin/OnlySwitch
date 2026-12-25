import Foundation
import OnlyControl
import RemoteCore
import Switches
import Testing
@testable import AppFeature

@MainActor
private final class MediaCommandLog {
    var commands: [(RemoteMediaCommand, OnlyControlMediaSource)] = []
}

private func request(_ id: RemoteControlID, _ action: RemoteControlAction) -> RemoteActionRequest {
    .init(requestID: UUID(), controlID: id, action: action)
}

@MainActor
struct RemoteMediaRouterTests {
    @Test func mediaCommandRunsThroughNowPlayingForTheFourPlayers() async {
        let log = MediaCommandLog()
        let cases: [(SwitchType, RemoteControlID, OnlyControlMediaSource)] = [
            (.radioStation, .radioPlayer, .radio), (.applemusic, .appleMusicPlayer, .appleMusic), (.spotify, .spotifyPlayer, .spotify),
            (.backNoises, .backNoisesPlayer, .backgroundNoise),
        ]
        for (type, id, source) in cases {
            let control = FakeSwitch(type: type, visible: true)
            let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                             performMedia: { command, source in log.commands.append((command, source)) })
            let result = await router.perform(request(id, .media(.next)))
            #expect(result.error == nil)
            #expect(control.operationCount == 0)
            #expect(log.commands.last?.0 == .next)
            #expect(log.commands.last?.1 == source)
        }
    }

    @Test func mediaCommandIsRejectedForOtherControls() async {
        let log = MediaCommandLog()
        for type in [SwitchType.darkMode] {
            let control = FakeSwitch(type: type, visible: true)
            let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                             performMedia: { command, source in log.commands.append((command, source)) })
            let result = await router.perform(request(.init(kind: .builtIn, value: String(type.legacyIdentifier)), .media(.playPause)))
            #expect(result.error?.code == .actionNotSupported)
        }
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in nil },
                                         installedShortcutNames: { ["Focus"] },
                                         performMedia: { command, source in log.commands.append((command, source)) })
        #expect(await router.perform(request(.init(kind: .shortcut, value: "Focus"), .media(.next))).error?.code == .actionNotSupported)
        #expect(log.commands.isEmpty)
    }

    @Test func unavailablePlayerIsRejectedBeforeRunning() async {
        let log = MediaCommandLog()
        let control = FakeSwitch(type: .spotify, visible: false)
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                         performMedia: { command, source in log.commands.append((command, source)) })
        #expect(await router.perform(request(.spotifyPlayer, .media(.playPause))).error?.code == .controlUnavailable)
        #expect(log.commands.isEmpty)
    }

    @Test func existingPlayerToggleStillUsesSetState() async {
        let control = FakeSwitch(type: .radioStation, visible: true)
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                         performMedia: { _, _ in Issue.record("must not run") })
        #expect(await router.perform(request(.radioPlayer, .setState(true))).error == nil)
        #expect(control.operationCount == 1)
    }

    @Test func providerAttachesMediaOnlyToMediaPlayers() async throws {
        let media = RemoteMediaStatus(title: "Jazz FM", subtitle: nil, isPlaying: true, commands: [.playPause],
                                      access: .notRequired, artwork: nil)
        let provider = RemoteCatalogProvider(
            builtIns: { [.radioStation, .darkMode] },
            makeBuiltIn: { FakeSwitch(type: $0, visible: true) },
            shortcutNames: { [] },
            evolutions: { [] },
            mediaStatus: { $0 == .radioStation ? media : nil }
        )
        #expect(try await provider.status(.radioPlayer, 7).media == media)
        #expect(try await provider.status(.radioPlayer, 7).revision == 7)
        #expect(try await provider.status(.init(kind: .builtIn, value: "2"), 8).media == nil)
    }
}

struct RemoteMediaHostTests {
    private static let pairingCode = "ABCDEFGH2345"
    private static let media = RemoteMediaStatus(
        title: "Jazz FM", subtitle: "Live", isPlaying: true, commands: [.playPause, .next],
        access: .notRequired, artwork: .init(digest: "d1", data: Data([9, 9]))
    )

    private func connect(version: RemoteProtocolVersion, log: MediaCommandLog) async throws -> (RemoteHost, RemoteHostTestClient) {
        let descriptor = RemoteControlDescriptor(
            id: .radioPlayer, title: "Radio Player", behavior: .player, icon: .systemSymbol("radio"),
            isAvailable: true, unavailableReason: nil, isDestructive: false,
            supportsStatus: true, supportsSecondaryInformation: true
        )
        let (router, provider) = await MainActor.run {
            let control = FakeSwitch(type: .radioStation, visible: true)
            let router = RemoteCommandRouter(resolveBuiltIn: { _ in control },
                                             performMedia: { command, source in log.commands.append((command, source)) })
            let provider = RemoteCatalogProvider(
                catalog: { [descriptor] },
                status: { id, revision in
                    RemoteControlStatus(id: id, isAvailable: true, unavailableReason: nil, isOn: true,
                                        secondaryInformation: "Jazz FM", isProcessing: false, revision: revision,
                                        updatedAt: .now, media: Self.media)
                }
            )
            return (router, provider)
        }
        let host = RemoteHost.testing(catalog: [descriptor], catalogProvider: provider, router: router, pairingCode: Self.pairingCode)
        let endpoint = try await host.startForTesting(port: 0)
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: version)
        try await client.pair(code: Self.pairingCode)
        return (host, client)
    }

    @Test(.timeLimit(.minutes(1)))
    func currentPeerReceivesMediaAndCanSendCommands() async throws {
        let log = await MediaCommandLog()
        let (host, client) = try await connect(version: .current, log: log)
        defer { Task { await host.stop() } }
        try await client.subscribe([.radioPlayer])
        #expect(try await client.nextStatus(for: .radioPlayer).media == Self.media)
        let result = try await client.send(request(.radioPlayer, .media(.next)))
        #expect(result.error == nil)
        #expect(await MainActor.run { log.commands.map { $0.0 } } == [.next])
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyPeerGetsNoMediaAndMediaActionsAskForAnUpgrade() async throws {
        let log = await MediaCommandLog()
        let (host, client) = try await connect(version: .init(major: 1, minor: 12), log: log)
        defer { Task { await host.stop() } }
        try await client.subscribe([.radioPlayer])
        let status = try await client.nextStatus(for: .radioPlayer)
        #expect(status.media == nil)
        #expect(status.secondaryInformation == "Jazz FM")
        let result = try await client.send(request(.radioPlayer, .media(.playPause)))
        #expect(result.error?.code == .upgradeRequired)
        try await client.sendMessage(.ping(5))   // the session stays open
        var reply = try await client.nextMessage()
        while case .statusChanged = reply { reply = try await client.nextMessage() }   // a refresh may come first
        #expect(reply == .pong(5))
        #expect(await MainActor.run { log.commands.isEmpty })
        await client.close()
    }
}
