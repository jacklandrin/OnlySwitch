import Foundation
import os
import RemoteCore
import RemoteTransport
import Testing
import Switches
@testable import AppFeature

struct RemoteHostIntegrationTests {
    @Test(.timeLimit(.minutes(1)))
    func fixedPortCanBeReboundImmediatelyAfterStopOrRestart() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "23456789ABCD")
        guard case let .hostPort(_, port) = try await host.startForTesting(port: 0) else {
            Issue.record("Expected a host and port")
            return
        }
        for attempt in 0..<20 {
            // Alternate an explicit stop with the implicit stop performed by a rename.
            if attempt.isMultiple(of: 2) { await host.stop() }
            _ = try await host.startForTesting(port: port.rawValue)
        }
        await host.stop()
    }

    @Test(.timeLimit(.minutes(1)))
    func pairingInvitationMatchesListeningIdentityAndPortAndClearsAfterStop() async throws {
        let macID = UUID()
        let identityReads = OSAllocatedUnfairLock(initialState: 0)
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [], router: router, pairingCode: "23456789ABCD",
            installationIDProvider: {
                identityReads.withLock { count in
                    count += 1
                    return count == 1 ? macID : UUID()
                }
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        do {
            guard case let .hostPort(_, port) = endpoint else {
                Issue.record("Expected actual bound port")
                await host.stop()
                return
            }
            let window = try #require(await host.activePairingWindow())
            let invitation = try #require(try await host.pairingInvitation(
                window: window, lan: "192.168.1.12", tailscale: "100.80.20.1"
            ))
            #expect(invitation.macID == macID)
            #expect(invitation.code == window.code)
            #expect(invitation.expiresAt == window.expiresAt)
            #expect(invitation.lan?.port == port.rawValue)
            #expect(invitation.tailscale?.port == port.rawValue)
            await host.stop()
            #expect(try await host.pairingInvitation(window: window, lan: nil, tailscale: nil) == nil)
        } catch {
            await host.stop()
            throw error
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func authenticatedCodexUsageReturnsCorrelatedEncryptedSnapshot() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let snapshot = RemoteCodexUsageSnapshot(
            account: .init(email: "person@example.com", plan: "Plus"),
            session: .init(remainingPercent: 72, resetAt: nil),
            weekly: nil,
            resetCredits: .unavailable,
            creditBalance: .unlimited,
            source: .cli,
            fetchedAt: Date(timeIntervalSince1970: 1_800_000_000),
            activity: nil
        )
        let host = RemoteHost.testing(
            catalog: [], router: router, pairingCode: "ABCDEFGH2345",
            codexUsage: { includeActivity in
                #expect(includeActivity == false)
                return .success(snapshot)
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        try await client.pair(code: "ABCDEFGH2345")
        let request = RemoteCodexUsageRequest(requestID: UUID(), includeLocalActivity: false)
        let result = try await client.requestCodexUsage(request)
        #expect(result.requestID == request.requestID)
        #expect(try result.result.get() == snapshot)
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyCodexRequestReturnsUpgradeWithoutInvokingProvider() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [], router: router, pairingCode: "ABCDEFGH2345",
            codexUsage: { _ in
                Issue.record("A legacy peer must not invoke Codex usage")
                return .failure(.init(code: .executionFailed, message: "Unexpected request"))
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 4))
        try await client.pair(code: "ABCDEFGH2345")
        let request = RemoteCodexUsageRequest(requestID: UUID(), includeLocalActivity: true)
        let result = try await client.requestCodexUsage(request)
        #expect(result.requestID == request.requestID)
        guard case let .failure(error) = result.result else {
            Issue.record("Expected an upgrade response")
            return
        }
        #expect(error.code == .upgradeRequired)
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func authenticatedClaudeUsageReturnsCorrelatedEncryptedSnapshot() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let snapshot = RemoteClaudeUsageSnapshot(
            account: .init(email: "person@example.com", plan: "Plus"),
            session: .init(remainingPercent: 72, resetAt: nil),
            weekly: nil,
            models: [],
            extraUsage: nil,
            fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let host = RemoteHost.testing(
            catalog: [], router: router, pairingCode: "ABCDEFGH2345",
            claudeUsage: {
                return .success(snapshot)
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        try await client.pair(code: "ABCDEFGH2345")
        let request = RemoteClaudeUsageRequest(requestID: UUID())
        let result = try await client.requestClaudeUsage(request)
        #expect(result.requestID == request.requestID)
        #expect(try result.result.get() == snapshot)
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyClaudeRequestReturnsUpgradeWithoutInvokingProvider() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [], router: router, pairingCode: "ABCDEFGH2345",
            claudeUsage: {
                Issue.record("A legacy peer must not invoke Claude usage")
                return .failure(.init(code: .executionFailed, message: "Unexpected request"))
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 6))
        try await client.pair(code: "ABCDEFGH2345")
        let request = RemoteClaudeUsageRequest(requestID: UUID())
        let result = try await client.requestClaudeUsage(request)
        #expect(result.requestID == request.requestID)
        guard case let .failure(error) = result.result else {
            Issue.record("Expected an upgrade response")
            return
        }
        #expect(error.code == .upgradeRequired)
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func authenticatedSystemMonitorSubscriptionStreamsAndCancelsDeterministically() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let snapshot = SystemMonitorSnapshot(
            timestamp: Date(timeIntervalSince1970: 1_800_000_000),
            cpuUsage: .available(0.42),
            memory: .available(.init(totalBytes: 16_000, usedBytes: 8_000))
        )
        let probe = SystemMonitorStreamProbe()
        let (stream, continuation) = AsyncThrowingStream.makeStream(
            of: SystemMonitorSnapshot.self,
            throwing: Error.self
        )
        continuation.onTermination = { _ in
            Task { await probe.recordCancellation() }
        }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            systemMonitorSnapshots: { stream }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer {
            continuation.finish()
            Task { await host.stop() }
        }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        try await client.pair(code: "ABCDEFGH2345")

        try await client.setSystemMonitorStreaming(true)
        continuation.yield(snapshot)
        #expect(try await client.nextMessage() == .systemMonitorSnapshot(snapshot))

        try await client.setSystemMonitorStreaming(false)
        await probe.waitForCancellation()
    }

    @Test(.timeLimit(.minutes(1)))
    func legacyPeerCompletesItsNormalAuthenticatedFlowWithoutMonitorMessages() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(
            to: endpoint,
            version: .init(major: 1, minor: 3)
        )

        try await client.pair(code: "ABCDEFGH2345")
        #expect(try await client.catalog() == [])
    }

    @Test(.timeLimit(.minutes(1)))
    func soundMixerTabSubscriptionStreamsAndStopsForCurrentPeer() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let snapshot = Self.soundMixerSnapshot(revision: 1)
        let probe = SystemMonitorStreamProbe()
        let (stream, continuation) = AsyncThrowingStream.makeStream(
            of: RemoteSoundMixerSnapshot.self,
            throwing: Error.self
        )
        continuation.onTermination = { _ in
            Task { await probe.recordCancellation() }
        }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            soundMixerSnapshots: { stream }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer {
            continuation.finish()
            Task { await host.stop() }
        }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 8))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.soundMixerSubscriptionUpdate(true))
        continuation.yield(snapshot)
        #expect(try await client.nextMessage() == .soundMixerSnapshot(snapshot))

        try await client.sendMessage(.soundMixerSubscriptionUpdate(false))
        await probe.waitForCancellation()
        continuation.yield(Self.soundMixerSnapshot(revision: 2))
        try await client.sendMessage(.ping(7))
        #expect(try await client.nextMessage() == .pong(7))
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func legacySoundMixerTabSubscriptionIsRejectedWithoutStreaming() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            soundMixerSnapshots: {
                Issue.record("A legacy peer must not start the Sound Mixer stream")
                return AsyncThrowingStream { $0.finish() }
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 7))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.soundMixerSubscriptionUpdate(true))
        await #expect(throws: (any Error).self) {
            _ = try await client.nextMessage()
        }
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func legacySoundMixerCommandsKeepBasicControlsAndRejectTabCommands() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let snapshot = Self.soundMixerSnapshot(revision: 3)
        let received = OSAllocatedUnfairLock<[RemoteSoundMixerCommand]>(initialState: [])
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            soundMixerCommand: { command in
                received.withLock { $0.append(command) }
                return snapshot
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 7))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.soundMixerCommand(.setAppVolume(id: "com.example.app", volume: 40)))
        #expect(try await client.nextMessage() == .soundMixerSnapshot(snapshot))

        try await client.sendMessage(.soundMixerCommand(.setAppEqualizerGain(id: "com.example.app", band: 2, gain: 6)))
        await #expect(throws: (any Error).self) {
            _ = try await client.nextMessage()
        }
        #expect(received.withLock { $0 } == [.setAppVolume(id: "com.example.app", volume: 40)])
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func brightnessSubscriptionStreamsForSessionAndCancelsOnSessionEnd() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let snapshot = Self.brightnessSnapshot(level: 0.4)
        let probe = SystemMonitorStreamProbe()
        let hostIDs = OSAllocatedUnfairLock<[UUID]>(initialState: [])
        let (stream, continuation) = AsyncStream.makeStream(of: RemoteBrightnessSnapshot.self)
        continuation.onTermination = { _ in
            Task { await probe.recordCancellation() }
        }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            brightnessSnapshots: { hostID in
                hostIDs.withLock { $0.append(hostID) }
                return stream
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer {
            continuation.finish()
            Task { await host.stop() }
        }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 8))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.brightnessSubscriptionUpdate(true))
        continuation.yield(snapshot)
        #expect(try await client.nextMessage() == .brightnessSnapshot(snapshot))
        #expect(hostIDs.withLock { $0.count } == 1)

        await client.close()
        await probe.waitForCancellation()
    }

    @Test(.timeLimit(.minutes(1)))
    func brightnessCommandRepliesWithProviderSnapshot() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let snapshot = Self.brightnessSnapshot(level: 0.75)
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            brightnessCommand: { command in
                #expect(command == .setLevel(displayID: 1, level: 0.75))
                return snapshot
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 8))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.brightnessCommand(.setLevel(displayID: 1, level: 0.75)))
        #expect(try await client.nextMessage() == .brightnessSnapshot(snapshot))
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func soundMixerCommandFailureKeepsSessionOpen() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            soundMixerCommand: { _ in
                throw RemoteProtocolError(code: .controlNotFound, message: "App is gone")
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 8))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.soundMixerCommand(.setAppEqualizerGain(id: "com.example.app", band: 2, gain: 6)))
        try await client.sendMessage(.ping(11))
        #expect(try await client.nextMessage() == .pong(11))
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func brightnessCommandFailureKeepsSessionOpen() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            brightnessCommand: { _ in
                throw RemoteProtocolError(code: .controlUnavailable, message: "Display is not controllable")
            }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 8))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.brightnessCommand(.setLevel(displayID: 1, level: 0.5)))
        try await client.sendMessage(.ping(12))
        #expect(try await client.nextMessage() == .pong(12))
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func menuBarSpacingStreamsForSessionAndCancelsOnUnsubscribeAndSessionEnd() async throws {
        let snapshot = Self.menuBarSpacingSnapshot(spacing: 8)
        let hostIDs = OSAllocatedUnfairLock<[UUID]>(initialState: [])
        let (ends, ended) = AsyncStream.makeStream(of: Void.self)
        var service = RemoteMenuBarSpacingService.unavailable
        service.snapshots = { hostID in
            hostIDs.withLock { $0.append(hostID) }
            return AsyncStream { continuation in
                continuation.onTermination = { _ in ended.yield() }
                continuation.yield(snapshot)
            }
        }
        let (host, client) = try await Self.connectMenuBarSpacing(service)
        defer { Task { await host.stop() } }
        var end = ends.makeAsyncIterator()

        try await client.sendMessage(.menuBarSpacingSubscriptionUpdate(true))
        #expect(try await client.nextMessage() == .menuBarSpacingSnapshot(snapshot))
        try await client.sendMessage(.menuBarSpacingSubscriptionUpdate(false))
        await end.next()

        try await client.sendMessage(.menuBarSpacingSubscriptionUpdate(true))
        #expect(try await client.nextMessage() == .menuBarSpacingSnapshot(snapshot))
        await client.close()
        await end.next()
        // One host for the whole session, so the store never counts a phone twice.
        #expect(hostIDs.withLock { $0.count } == 2)
        #expect(hostIDs.withLock { Set($0).count } == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func menuBarSpacingCommandRepliesWithProviderSnapshot() async throws {
        let snapshot = Self.menuBarSpacingSnapshot(spacing: 4)
        let received = OSAllocatedUnfairLock<[RemoteMenuBarSpacingCommand]>(initialState: [])
        var service = RemoteMenuBarSpacingService.unavailable
        service.perform = { command in
            received.withLock { $0.append(command) }
            return snapshot
        }
        let (host, client) = try await Self.connectMenuBarSpacing(service)
        defer { Task { await host.stop() } }

        let commands: [RemoteMenuBarSpacingCommand] = [.setSpacing(4), .reset, .refreshApps, .apply(appIDs: ["craft|2|20"])]
        for command in commands {
            try await client.sendMessage(.menuBarSpacingCommand(command))
            #expect(try await client.nextMessage() == .menuBarSpacingSnapshot(snapshot))
        }
        #expect(received.withLock { $0 } == commands)
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func menuBarSpacingCommandFailureKeepsSessionOpen() async throws {
        // `.unavailable` refuses every command.
        let (host, client) = try await Self.connectMenuBarSpacing(.unavailable)
        defer { Task { await host.stop() } }

        try await client.sendMessage(.menuBarSpacingCommand(.setSpacing(99)))
        try await client.sendMessage(.ping(15))
        #expect(try await client.nextMessage() == .pong(15))
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [
        RemoteMessage.menuBarSpacingSubscriptionUpdate(true), .menuBarSpacingCommand(.reset),
    ])
    func menuBarSpacingMessagesFromOneFourteenPeerCloseSession(message: RemoteMessage) async throws {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let service = RemoteMenuBarSpacingService(
            snapshots: { _ in
                calls.withLock { $0 += 1 }
                return AsyncStream { $0.finish() }
            },
            perform: { _ in
                calls.withLock { $0 += 1 }
                return Self.menuBarSpacingSnapshot(spacing: 4)
            }
        )
        let (host, client) = try await Self.connectMenuBarSpacing(service, version: .init(major: 1, minor: 14))
        defer { Task { await host.stop() } }

        try await client.sendMessage(message)
        await #expect(throws: (any Error).self) { _ = try await client.nextMessage() }
        #expect(calls.withLock { $0 } == 0)
        await client.close()
    }

    private static func connectMenuBarSpacing(
        _ service: RemoteMenuBarSpacingService, version: RemoteProtocolVersion = .init(major: 1, minor: 15)
    ) async throws -> (RemoteHost, RemoteHostTestClient) {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345", menuBarSpacing: service)
        let endpoint = try await host.startForTesting(port: 0)
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: version)
        try await client.pair(code: "ABCDEFGH2345")
        return (host, client)
    }

    private static func menuBarSpacingSnapshot(spacing: Int) -> RemoteMenuBarSpacingSnapshot {
        RemoteMenuBarSpacingSnapshot(
            revision: 1, spacing: spacing, appsStatus: .complete,
            apps: [.init(id: "craft|2|20", name: "Craft", hasDockIcon: true, isPending: true)], manualNames: [],
            ownAppIsPending: false, isApplying: false, completed: 0, total: 0, problems: []
        )
    }

    @Test(.timeLimit(.minutes(1)))
    func screenshotsSubscriptionStreamsLibraryAndCancelsOnUnsubscribe() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let library = RemoteScreenshotLibrary(revision: 1, isCollectionEnabled: true, items: [Self.screenshotItem])
        let probe = SystemMonitorStreamProbe()
        let (stream, continuation) = AsyncStream.makeStream(of: RemoteScreenshotLibrary.self)
        continuation.onTermination = { _ in Task { await probe.recordCancellation() } }
        var service = RemoteScreenshotsService.unavailable
        service.libraries = { _ in stream }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345", screenshots: service)
        let endpoint = try await host.startForTesting(port: 0)
        defer { continuation.finish(); Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 9))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.screenshotsSubscriptionUpdate(true))
        continuation.yield(library)
        #expect(try await client.nextMessage() == .screenshotsLibrary(library))
        try await client.sendMessage(.screenshotsSubscriptionUpdate(false))
        await probe.waitForCancellation()
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func screenshotsLibraryStreamCancelsOnSessionEnd() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let library = RemoteScreenshotLibrary(revision: 1, isCollectionEnabled: true, items: [Self.screenshotItem])
        let probe = SystemMonitorStreamProbe()
        let (stream, continuation) = AsyncStream.makeStream(of: RemoteScreenshotLibrary.self)
        continuation.onTermination = { _ in Task { await probe.recordCancellation() } }
        var service = RemoteScreenshotsService.unavailable
        service.libraries = { _ in stream }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345", screenshots: service)
        let endpoint = try await host.startForTesting(port: 0)
        defer { continuation.finish(); Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 9))
        try await client.pair(code: "ABCDEFGH2345")

        try await client.sendMessage(.screenshotsSubscriptionUpdate(true))
        continuation.yield(library)
        #expect(try await client.nextMessage() == .screenshotsLibrary(library))
        await client.close()
        await probe.waitForCancellation()
    }

    @Test(.timeLimit(.minutes(1)))
    func screenshotRequestsBeforeSubscribingFailWithoutClosingSession() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let deleted = OSAllocatedUnfairLock<[[UUID]]>(initialState: [])
        var service = RemoteScreenshotsService.unavailable
        service.delete = { ids in deleted.withLock { $0.append(ids) }; return [] }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345", screenshots: service)
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 9))
        try await client.pair(code: "ABCDEFGH2345")
        let requestID = UUID()

        try await client.sendMessage(.screenshotDeleteRequest(.init(requestID: requestID, ids: [Self.screenshotItem.id])))
        guard case let .screenshotRequestFailed(failure) = try await client.nextMessage() else {
            Issue.record("Expected a request failure"); return
        }
        #expect(failure.requestID == requestID)
        #expect(deleted.withLock { $0 }.isEmpty)
        try await client.sendMessage(.ping(7))
        #expect(try await client.nextMessage() == .pong(7))
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func screenshotThumbnailImageAndDeleteRepliesCarryRequestIDs() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let item = Self.screenshotItem
        let thumbnail = try RemoteScreenshotThumbnail(itemID: item.id, revision: item.revision, jpegData: Data([1, 2, 3]))
        let original = Data(repeating: 5, count: RemoteScreenshotLimits.maximumChunkBytes + 3)
        let (libraryStream, libraryContinuation) = AsyncStream.makeStream(of: RemoteScreenshotLibrary.self)
        let service = RemoteScreenshotsService(
            libraries: { _ in libraryStream },
            thumbnails: { ids in ([thumbnail], ids.filter { $0 != item.id }) },
            image: { id, revision, _ async throws(RemoteProtocolError) in
                guard id == item.id, revision == item.revision else { throw .init(code: .controlNotFound, message: "gone") }
                return ("public.png", original)
            },
            delete: { _ in [] }
        )
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345", screenshots: service)
        let endpoint = try await host.startForTesting(port: 0)
        defer { libraryContinuation.finish(); Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 9))
        try await client.pair(code: "ABCDEFGH2345")
        try await client.sendMessage(.screenshotsSubscriptionUpdate(true))

        let other = UUID()
        let thumbnailsID = UUID()
        try await client.sendMessage(.screenshotThumbnailsRequest(.init(requestID: thumbnailsID, ids: [item.id, other])))
        #expect(try await client.nextMessage() == .screenshotThumbnailsResult(.init(requestID: thumbnailsID, thumbnails: [thumbnail], missingIDs: [other])))

        let imageRequest = RemoteScreenshotImageRequest(requestID: UUID(), itemID: item.id, revision: item.revision)
        try await client.sendMessage(.screenshotImageRequest(imageRequest))
        let expected = try RemoteScreenshotImageEncoder.messages(request: imageRequest, contentType: "public.png", data: original)
        #expect(expected.count == 3)
        for message in expected { #expect(try await client.nextMessage() == message) }

        let staleRequest = RemoteScreenshotImageRequest(requestID: UUID(), itemID: item.id, revision: item.revision + 1)
        try await client.sendMessage(.screenshotImageRequest(staleRequest))
        #expect(try await client.nextMessage() == .screenshotRequestFailed(.init(requestID: staleRequest.requestID, error: .init(code: .controlNotFound, message: "gone"))))

        let deleteID = UUID()
        try await client.sendMessage(.screenshotDeleteRequest(.init(requestID: deleteID, ids: [item.id])))
        #expect(try await client.nextMessage() == .screenshotDeleteResult(.init(requestID: deleteID, failedIDs: [])))
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func recordingsReachOnlyOneTenPeers() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let imageID = UUID(uuidString: "00000000-0000-0000-0000-00000000C011")!
        let movieID = UUID(uuidString: "00000000-0000-0000-0000-00000000C012")!
        let (service, movie) = try await RemoteScreenshotsProviderTests.mixedService(imageID: imageID, movieID: movieID)
        // Pairing codes are single-use, so each peer gets its own host.
        let legacyHost = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345", screenshots: service)
        let modernHost = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345", screenshots: service)
        let legacyEndpoint = try await legacyHost.startForTesting(port: 0)
        let modernEndpoint = try await modernHost.startForTesting(port: 0)
        defer { Task { await legacyHost.stop(); await modernHost.stop() } }

        let legacy = try await RemoteHostTestClient.connect(to: legacyEndpoint, version: .init(major: 1, minor: 9))
        try await legacy.pair(code: "ABCDEFGH2345")
        try await legacy.sendMessage(.screenshotsSubscriptionUpdate(true))
        guard case let .screenshotsLibrary(legacyLibrary) = try await legacy.nextMessage() else {
            Issue.record("Expected a library"); return
        }
        #expect(legacyLibrary.items.map(\.id) == [imageID])
        let hiddenRequest = RemoteScreenshotImageRequest(requestID: UUID(), itemID: movieID, revision: 0)
        try await legacy.sendMessage(.screenshotImageRequest(hiddenRequest))
        guard case let .screenshotRequestFailed(failure) = try await legacy.nextMessage() else {
            Issue.record("Expected a request failure"); return
        }
        #expect(failure.requestID == hiddenRequest.requestID)
        await legacy.close()

        let modern = try await RemoteHostTestClient.connect(to: modernEndpoint, version: .init(major: 1, minor: 10))
        try await modern.pair(code: "ABCDEFGH2345")
        try await modern.sendMessage(.screenshotsSubscriptionUpdate(true))
        guard case let .screenshotsLibrary(library) = try await modern.nextMessage() else {
            Issue.record("Expected a library"); return
        }
        #expect(library.items.map(\.id) == [imageID, movieID])
        let recording = try #require(library.items.first { $0.id == movieID })
        #expect(recording.isRecording)

        let request = RemoteScreenshotImageRequest(requestID: UUID(), itemID: movieID, revision: recording.revision)
        try await modern.sendMessage(.screenshotImageRequest(request))
        guard case let .screenshotImageManifest(manifest) = try await modern.nextMessage() else {
            Issue.record("Expected a manifest"); return
        }
        #expect(manifest.contentType == recording.contentType)
        var assembler = RemoteScreenshotImageAssembler(manifest: manifest)
        while assembler.isComplete == false {
            guard case let .screenshotImageChunk(chunk) = try await modern.nextMessage() else {
                Issue.record("Expected a chunk"); return
            }
            try assembler.append(chunk)
        }
        let original = try Data(contentsOf: movie)
        #expect(try assembler.data() == original)
        #expect(original.count == recording.byteCount)
        await modern.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func screenshotMessagesFromOneEightPeerCloseSession() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: .init(major: 1, minor: 8))
        try await client.pair(code: "ABCDEFGH2345")
        try await client.sendMessage(.screenshotsSubscriptionUpdate(true))
        await #expect(throws: (any Error).self) { _ = try await client.nextMessage() }
        await client.close()
    }

    private static let screenshotItem = RemoteScreenshotItem(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000C001")!,
        fileName: "Screenshot.png", contentType: "public.png",
        createdAt: Date(timeIntervalSince1970: 1_800_000_000), isPinned: false, revision: 1, byteCount: 10
    )

    private static func soundMixerSnapshot(revision: UInt64) -> RemoteSoundMixerSnapshot {
        RemoteSoundMixerSnapshot(revision: revision, isEnabled: true, systemVolume: 50, output: nil, apps: [])
    }

    private static func brightnessSnapshot(level: Double) -> RemoteBrightnessSnapshot {
        RemoteBrightnessSnapshot(
            revision: 1,
            displays: [.init(id: 1, name: "Built-in Display", control: .native, level: level, hasError: false)]
        )
    }

    @Test
    func preparedReplacementDoesNotReplaceCommittedCredential() async throws {
        let store = RemoteCredentialStore.inMemory()
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000920")!
        let old = PairedRemoteDevice(
            id: id,
            name: "Phone",
            credential: Data(repeating: 1, count: 32),
            createdAt: .distantPast,
            lastConnectedAt: nil
        )
        let candidate = PairedRemoteDevice(
            id: id,
            name: "Phone",
            credential: Data(repeating: 2, count: 32),
            createdAt: .now,
            lastConnectedAt: nil
        )
        try await store.save(old)
        let transactionID = UUID()

        try await store.prepareReplacement(
            candidate,
            transactionID: transactionID,
            expiresAt: .distantFuture
        )

        #expect(try await store.load(old.id) == old)
        #expect(try await store.transactionStatus(transactionID) == .prepared)
        _ = try await store.finalizePrepared(transactionID)
        #expect(try await store.load(old.id)?.credential == candidate.credential)
        #expect(try await store.transactionStatus(transactionID) == .committed)
    }

    @Test
    func abortAndExpiryRestorePreviousCredentialIdempotently() async throws {
        let store = RemoteCredentialStore.inMemory()
        let existingID = UUID(uuidString: "00000000-0000-0000-0000-000000000921")!
        let old = PairedRemoteDevice(
            id: existingID,
            name: "Phone",
            credential: Data(repeating: 1, count: 32),
            createdAt: .distantPast,
            lastConnectedAt: nil
        )
        let replacement = PairedRemoteDevice(
            id: existingID,
            name: "Phone",
            credential: Data(repeating: 2, count: 32),
            createdAt: .now,
            lastConnectedAt: nil
        )
        try await store.save(old)
        let replacementID = UUID()
        try await store.prepareReplacement(
            replacement,
            transactionID: replacementID,
            expiresAt: .distantFuture
        )
        try await store.abortPrepared(replacementID)
        try await store.abortPrepared(replacementID)
        #expect(try await store.load(existingID) == old)
        #expect(try await store.transactionRetainsPreviousCredentialForTesting(replacementID) == false)
        let restartedAfterAbort = await store.restartedInMemoryForTesting()
        #expect(try await restartedAfterAbort.transactionRetainsPreviousCredentialForTesting(replacementID) == false)

        let newID = UUID(uuidString: "00000000-0000-0000-0000-000000000922")!
        let newDevice = PairedRemoteDevice(
            id: newID,
            name: "Tablet",
            credential: Data(repeating: 3, count: 32),
            createdAt: .now,
            lastConnectedAt: nil
        )
        let expiringID = UUID()
        try await store.prepareReplacement(
            newDevice,
            transactionID: expiringID,
            expiresAt: Date(timeIntervalSince1970: 10)
        )
        try await store.recoverExpiredTransactions(now: Date(timeIntervalSince1970: 11))
        #expect(try await store.load(newID) == nil)
        #expect(try await store.transactionStatus(expiringID) == .aborted)
        #expect(try await store.transactionRetainsPreviousCredentialForTesting(expiringID) == false)
    }

    @Test(.timeLimit(.minutes(1)))
    func prepareDoesNotReplaceCommittedCredential() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let originalClient = try await RemoteHostTestClient.connect(to: endpoint)
        try await originalClient.pair(code: "ABCDEFGH2345")
        let original = try #require(try await host.pairedDevices().first)
        _ = await host.startPairing()
        let repairClient = try await RemoteHostTestClient.connect(to: endpoint, deviceID: original.id)

        let prepared = try await repairClient.preparePairing(code: "ABCDEFGH2345")

        #expect(try await host.pairedDevices().first == original)
        try await repairClient.sendTransaction(.pairingAbort(.init(transactionID: prepared.transactionID)))
        #expect(try await repairClient.receiveTransactionStatus().state == .aborted)
    }

    @Test(.timeLimit(.minutes(1)))
    func provisionalPeerRejectsAction() async throws {
        let control = await MainActor.run { FakeSwitch(type: .darkMode, visible: true) }
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in control }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        _ = try await client.preparePairing(code: "ABCDEFGH2345")
        let request = RemoteActionRequest(
            requestID: UUID(),
            controlID: .init(kind: .builtIn, value: String(SwitchType.darkMode.legacyIdentifier)),
            action: .setState(true)
        )

        await #expect(throws: (any Error).self) {
            _ = try await client.send(request)
        }
        #expect(await MainActor.run { control.operationCount } == 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func provisionalHostRestartReconnectsWithCandidateAndCommitsIdempotently() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        let prepared = try await client.preparePairing(code: "ABCDEFGH2345")
        let deviceID = await client.id
        await host.stop()
        #expect(try await host.pairingTransactionStateForTesting(prepared.transactionID) == .prepared)
        let restartedEndpoint = try await host.startForTesting(port: 0)

        let recovery = try await RemoteHostTestClient.connect(to: restartedEndpoint, deviceID: deviceID)
        #expect(try await recovery.authenticate(credential: prepared.credential) == .authenticated)
        let commit = RemoteMessage.pairingCommit(.init(transactionID: prepared.transactionID))
        try await recovery.sendTransaction(commit)
        #expect(try await recovery.receiveTransactionStatus().state == .committed)
        try await recovery.sendTransaction(.pairingStatusRequest(.init(transactionID: prepared.transactionID)))
        #expect(try await recovery.receiveTransactionStatus().state == .committed)
        #expect(try await host.pairedDevices().first?.credential == prepared.credential)
    }

    @Test(.timeLimit(.minutes(1)))
    func provisionalHostRestartReconnectsWithCandidateAndAborts() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        let prepared = try await client.preparePairing(code: "ABCDEFGH2345")
        let deviceID = await client.id
        await host.stop()
        #expect(try await host.pairingTransactionStateForTesting(prepared.transactionID) == .prepared)
        let restartedEndpoint = try await host.startForTesting(port: 0)

        let recovery = try await RemoteHostTestClient.connect(to: restartedEndpoint, deviceID: deviceID)
        #expect(try await recovery.authenticate(credential: prepared.credential) == .authenticated)
        try await recovery.sendTransaction(.pairingAbort(.init(transactionID: prepared.transactionID)))
        #expect(try await recovery.receiveTransactionStatus().state == .aborted)
        #expect(try await host.pairedDevices().isEmpty)
    }

    @Test(.timeLimit(.minutes(1)))
    func provisionalHostRestartRejectsReconnectAfterDeviceEpochChanges() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let originalClient = try await RemoteHostTestClient.connect(to: endpoint)
        try await originalClient.pair(code: "ABCDEFGH2345")
        let original = try await originalClient.pairingIdentity()
        _ = await host.startPairing()
        let repairClient = try await RemoteHostTestClient.connect(
            to: endpoint,
            deviceID: original.deviceID
        )
        let prepared = try await repairClient.preparePairing(code: "ABCDEFGH2345")

        await host.stop()
        let restartedEndpoint = try await host.startForTesting(port: 0)
        try await host.revokePreservingCredentialForTesting(deviceID: original.deviceID)
        let recovery = try await RemoteHostTestClient.connect(
            to: restartedEndpoint,
            deviceID: original.deviceID
        )

        await #expect(throws: (any Error).self) {
            _ = try await recovery.authenticate(credential: prepared.credential)
        }
        #expect(await host.isRevokedForTesting(deviceID: original.deviceID))
        #expect(try await host.pairedDevices().first?.credential == original.credential)
    }

    @Test(.timeLimit(.minutes(1)))
    func abortRestoresPreviousCredential() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let oldClient = try await RemoteHostTestClient.connect(to: endpoint)
        try await oldClient.pair(code: "ABCDEFGH2345")
        let original = try #require(try await host.pairedDevices().first)
        _ = await host.startPairing()
        let repairClient = try await RemoteHostTestClient.connect(to: endpoint, deviceID: original.id)
        let prepared = try await repairClient.preparePairing(code: "ABCDEFGH2345")

        try await repairClient.sendTransaction(.pairingAbort(.init(transactionID: prepared.transactionID)))
        #expect(try await repairClient.receiveTransactionStatus().state == .aborted)
        #expect(try await host.pairedDevices().first == original)
    }

    @Test(.timeLimit(.minutes(1)))
    func commitIsIdempotent() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        let prepared = try await client.preparePairing(code: "ABCDEFGH2345")
        let command = RemoteMessage.pairingCommit(.init(transactionID: prepared.transactionID))

        try await client.sendTransaction(command)
        #expect(try await client.receiveTransactionStatus().state == .committed)
        try await client.sendTransaction(command)
        #expect(try await client.receiveTransactionStatus().state == .committed)
        #expect(try await host.pairedDevices().first?.credential == prepared.credential)
    }

    @Test(.timeLimit(.minutes(1)))
    func lostCommitConfirmationResolvesThroughStatus() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let boundary = AuthenticationResultBoundaryRecorder()
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            authenticationResultSender: { try await boundary.send($0) }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        let prepared = try await client.preparePairing(code: "ABCDEFGH2345")
        boundary.failNextSend()
        try await client.sendTransaction(.pairingCommit(.init(transactionID: prepared.transactionID)))
        await #expect(throws: (any Error).self) {
            _ = try await client.receiveTransactionStatus()
        }

        let recovery = try await RemoteHostTestClient.connect(to: endpoint, deviceID: await client.id)
        #expect(try await recovery.authenticate(credential: prepared.credential) == .authenticated)
        try await recovery.sendTransaction(.pairingStatusRequest(.init(transactionID: prepared.transactionID)))
        #expect(try await recovery.receiveTransactionStatus().state == .committed)
    }

    @Test
    func expiryRecoveryAbortsPreparedRecord() async throws {
        let store = RemoteCredentialStore.inMemory()
        let device = PairedRemoteDevice(
            id: UUID(),
            name: "Phone",
            credential: Data(repeating: 4, count: 32),
            createdAt: .now,
            lastConnectedAt: nil
        )
        let transactionID = UUID()
        try await store.prepareReplacement(
            device,
            transactionID: transactionID,
            expiresAt: Date(timeIntervalSince1970: 20)
        )

        try await store.recoverExpiredTransactions(now: Date(timeIntervalSince1970: 21))

        #expect(try await store.transactionStatus(transactionID) == .aborted)
        #expect(try await store.load(device.id) == nil)
    }

    @Test
    func mismatchedTransactionCandidateIsRejectedWithoutMutation() async throws {
        let store = RemoteCredentialStore.inMemory()
        let transactionID = UUID()
        let original = PairedRemoteDevice(
            id: UUID(),
            name: "Phone",
            credential: Data(repeating: 5, count: 32),
            createdAt: .now,
            lastConnectedAt: nil
        )
        var mismatch = original
        mismatch.name = "Different Phone"
        try await store.prepareReplacement(
            original,
            transactionID: transactionID,
            expiresAt: .distantFuture
        )

        await #expect(throws: RemoteProtocolError.self) {
            try await store.prepareReplacement(
                mismatch,
                transactionID: transactionID,
                expiresAt: .distantFuture
            )
        }

        #expect(try await store.transactionStatus(transactionID) == .prepared)
        #expect(try await store.load(original.id) == nil)
    }

    @Test
    func preparedTransactionCountIsBounded() async throws {
        let store = RemoteCredentialStore.inMemory()
        for byte in UInt8(0)..<UInt8(32) {
            try await store.prepareReplacement(
                .init(
                    id: UUID(),
                    name: "Phone",
                    credential: Data(repeating: byte, count: 32),
                    createdAt: .now,
                    lastConnectedAt: nil
                ),
                transactionID: UUID(),
                expiresAt: .distantFuture
            )
        }
        let overflow = PairedRemoteDevice(
            id: UUID(),
            name: "Overflow",
            credential: Data(repeating: 32, count: 32),
            createdAt: .now,
            lastConnectedAt: nil
        )

        await #expect(throws: RemoteProtocolError.self) {
            try await store.prepareReplacement(
                overflow,
                transactionID: UUID(),
                expiresAt: .distantFuture
            )
        }
        #expect(try await store.load(overflow.id) == nil)
    }

    @Test
    func revocationSerializesAgainstPreparedFinalization() async throws {
        let deviceID = UUID()
        let old = PairedRemoteDevice(
            id: deviceID,
            name: "Phone",
            credential: Data(repeating: 6, count: 32),
            createdAt: .distantPast,
            lastConnectedAt: nil
        )
        let candidate = PairedRemoteDevice(
            id: deviceID,
            name: "Phone",
            credential: Data(repeating: 7, count: 32),
            createdAt: .now,
            lastConnectedAt: nil
        )

        let revokeFirst = RemoteCredentialStore.inMemory()
        try await revokeFirst.save(old)
        let abortedID = UUID()
        try await revokeFirst.prepareReplacement(candidate, transactionID: abortedID, expiresAt: .distantFuture)
        #expect(try await revokeFirst.prepareAndDeleteForRevocation(deviceID) == old.credential)
        await #expect(throws: RemoteProtocolError.self) {
            _ = try await revokeFirst.finalizePrepared(abortedID)
        }
        #expect(try await revokeFirst.load(deviceID) == nil)

        let commitFirst = RemoteCredentialStore.inMemory()
        try await commitFirst.save(old)
        let committedID = UUID()
        try await commitFirst.prepareReplacement(candidate, transactionID: committedID, expiresAt: .distantFuture)
        _ = try await commitFirst.finalizePrepared(committedID)
        #expect(try await commitFirst.prepareAndDeleteForRevocation(deviceID) == candidate.credential)
        #expect(try await commitFirst.load(deviceID) == nil)
        #expect(try await commitFirst.loadRevocationVerifier(deviceID) == RemoteHandshakeCrypto.revocationVerifier(credential: candidate.credential))
    }

    @Test
    func verifierWrittenBeforeDeleteRejectsMatchingCredentialAfterRecovery() async throws {
        let deviceID = UUID()
        let revoked = PairedRemoteDevice(
            id: deviceID,
            name: "Phone",
            credential: Data(repeating: 8, count: 32),
            createdAt: .distantPast,
            lastConnectedAt: nil
        )
        let repaired = PairedRemoteDevice(
            id: deviceID,
            name: "Phone",
            credential: Data(repeating: 9, count: 32),
            createdAt: .now,
            lastConnectedAt: nil
        )
        let store = RemoteCredentialStore.inMemory(
            beforeRevocationDelete: { throw RevocationBoundaryFailure.injected }
        )
        try await store.save(revoked)

        await #expect(throws: RevocationBoundaryFailure.self) {
            _ = try await store.prepareAndDeleteForRevocation(deviceID)
        }

        let restarted = await store.restartedInMemoryForTesting()
        #expect(try await restarted.authenticationRecord(deviceID) == .revoked)
        try await restarted.save(repaired)
        #expect(try await restarted.authenticationRecord(deviceID) == .credential(repaired))
    }

    @Test(.timeLimit(.minutes(1)))
    func closeAfterDurableFinalizeDoesNotAuthenticateClosedPeer() async throws {
        try await assertCommitCloseRecovery(at: .afterFinalize)
    }

    @Test(.timeLimit(.minutes(1)))
    func closeBeforeHostAuthenticationDoesNotLeakAuthenticatedSession() async throws {
        try await assertCommitCloseRecovery(at: .beforeHostAuthentication)
    }

    @Test(.timeLimit(.minutes(1)))
    func closeDuringLifecycleCommitKeepsRepairRecoverable() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let gate = RemoteConditionalHostTestGate()
        let authenticationInvocations = AuthenticationInvocationRecorder()
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            commitStageReached: { reached in
                if reached == .duringLifecycleCommit { await gate.waitIfEnabled() }
                if reached == .afterLifecycleCommit { await gate.recordLifecycleCompleted() }
            },
            authenticatedSessionObserver: { authenticationInvocations.record() }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let originalClient = try await RemoteHostTestClient.connect(to: endpoint)
        try await originalClient.pair(code: "ABCDEFGH2345")
        let original = try await originalClient.pairingIdentity()
        try await host.revokePreservingCredentialForTesting(deviceID: original.deviceID)
        _ = await host.startPairing()
        authenticationInvocations.reset()
        await gate.enable()
        let repairClient = try await RemoteHostTestClient.connect(to: endpoint, deviceID: original.deviceID)
        let prepared = try await repairClient.preparePairing(code: "ABCDEFGH2345")
        try await repairClient.sendTransaction(.pairingCommit(.init(transactionID: prepared.transactionID)))
        await gate.waitUntilEntered()

        await host.closeSessionsForTesting()
        await gate.open()
        await gate.waitUntilLifecycleCompleted()
        await #expect(throws: (any Error).self) {
            _ = try await repairClient.receiveTransactionStatus()
        }
        #expect(await host.authenticatedSessionCountForTesting() == 0)
        #expect(await host.isRevokedForTesting(deviceID: original.deviceID) == false)
        #expect(authenticationInvocations.count == 0)

        let recovery = try await RemoteHostTestClient.connect(to: endpoint, deviceID: original.deviceID)
        #expect(try await recovery.authenticate(credential: prepared.credential) == .authenticated)
        try await recovery.sendTransaction(.pairingStatusRequest(.init(transactionID: prepared.transactionID)))
        #expect(try await recovery.receiveTransactionStatus().state == .committed)
    }

    @Test(.timeLimit(.minutes(1)))
    func minorOneClientCannotStartTransactionalPairing() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(
            to: endpoint,
            version: .init(major: 1, minor: 1)
        )

        await #expect(throws: (any Error).self) {
            _ = try await client.preparePairing(code: "ABCDEFGH2345")
        }
        #expect(try await host.pairedDevices().isEmpty)
    }

    private func assertCommitCloseRecovery(at stage: RemotePairingCommitStage) async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let gate = RemoteHostTestGate()
        let authenticationInvocations = AuthenticationInvocationRecorder()
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            commitStageReached: { reached in
                if reached == stage { await gate.wait() }
            },
            authenticatedSessionObserver: { authenticationInvocations.record() }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        let prepared = try await client.preparePairing(code: "ABCDEFGH2345")
        try await client.sendTransaction(.pairingCommit(.init(transactionID: prepared.transactionID)))
        await gate.waitUntilEntered()

        await host.closeSessionsForTesting()
        await gate.open()
        await #expect(throws: (any Error).self) {
            _ = try await client.receiveTransactionStatus()
        }
        #expect(await host.authenticatedSessionCountForTesting() == 0)
        #expect(authenticationInvocations.count == 0)

        let recovery = try await RemoteHostTestClient.connect(to: endpoint, deviceID: await client.id)
        #expect(try await recovery.authenticate(credential: prepared.credential) == .authenticated)
        try await recovery.sendTransaction(.pairingStatusRequest(.init(transactionID: prepared.transactionID)))
        #expect(try await recovery.receiveTransactionStatus().state == .committed)
    }

    @Test(.timeLimit(.minutes(1)))
    func pairsAuthenticatesAndDeduplicatesAnActionOverLoopback() async throws {
        let control = await MainActor.run { FakeSwitch(type: .darkMode, visible: true) }
        let router = await MainActor.run {
            RemoteCommandRouter(resolveBuiltIn: { _ in control })
        }
        let descriptor = RemoteControlDescriptor(
            id: .init(kind: .builtIn, value: String(SwitchType.darkMode.legacyIdentifier)),
            title: "Dark Mode",
            behavior: .switch,
            icon: .systemSymbol("moon"),
            isAvailable: true,
            unavailableReason: nil,
            isDestructive: false,
            supportsStatus: true,
            supportsSecondaryInformation: false
        )
        let host = RemoteHost.testing(
            catalog: [descriptor],
            router: router,
            pairingCode: "ABCDEFGH2345"
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)

        try await client.pair(code: "ABCDEFGH2345")
        #expect(try await client.catalog().contains { $0.title == "Dark Mode" })
        try await client.subscribe([descriptor.id])
        #expect(try await client.nextStatus(for: descriptor.id).id == descriptor.id)

        let request = RemoteActionRequest(
            requestID: UUID(),
            controlID: descriptor.id,
            action: .setState(true)
        )
        let first = try await client.send(request)
        let second = try await client.send(request)

        #expect(first == second)
        #expect(await MainActor.run { control.operationCount } == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func catalogChangesBroadcastOnlyAfterStructuralChangeAndRefreshUsesSameRevision() async throws {
        let id = RemoteControlID(kind: .shortcut, value: "Morning")
        let initial = RemoteControlDescriptor(
            id: id,
            title: "Morning",
            behavior: .button,
            icon: .systemSymbol("sunrise"),
            isAvailable: true,
            unavailableReason: nil,
            isDestructive: false,
            supportsStatus: false,
            supportsSecondaryInformation: false
        )
        let changed = RemoteControlDescriptor(
            id: id,
            title: "Morning",
            behavior: .button,
            icon: .systemSymbol("sunrise"),
            isAvailable: false,
            unavailableReason: "Shortcut is unavailable",
            isDestructive: false,
            supportsStatus: false,
            supportsSecondaryInformation: false
        )
        let source = IntegrationCatalogSource([initial])
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            catalogProvider: await source.provider,
            router: router,
            pairingCode: "ABCDEFGH2345"
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        try await client.pair(code: "ABCDEFGH2345")
        #expect(await client.authenticatedCatalogRevision == 1)
        #expect(try await client.catalogSnapshot() == .init(revision: 1, controls: [initial]))
        _ = await host.startPairing()
        let secondClient = try await RemoteHostTestClient.connect(to: endpoint)
        try await secondClient.pair(code: "ABCDEFGH2345")
        #expect(await secondClient.authenticatedCatalogRevision == 1)
        #expect(try await secondClient.catalogSnapshot() == .init(revision: 1, controls: [initial]))

        #expect(try await host.refreshCatalogForTesting() == nil)
        await source.set([changed])
        let snapshot = try #require(try await host.refreshCatalogForTesting())
        #expect(snapshot.revision == 2)
        #expect(try await client.nextMessage() == .catalogChanged(revision: 2))
        #expect(try await secondClient.nextMessage() == .catalogChanged(revision: 2))
        #expect(try await client.catalogSnapshot() == .init(revision: 2, controls: [changed]))
        #expect(try await secondClient.catalogSnapshot() == .init(revision: 2, controls: [changed]))
    }

    @Test(.timeLimit(.minutes(1)))
    func authenticationRevisionAdvanceAlwaysProducesInvalidation() async throws {
        let id = RemoteControlID(kind: .shortcut, value: "Morning")
        let initial = RemoteControlDescriptor(
            id: id, title: "Morning", behavior: .button, icon: .systemSymbol("sunrise"),
            isAvailable: true, unavailableReason: nil, isDestructive: false,
            supportsStatus: false, supportsSecondaryInformation: false
        )
        let changed = RemoteControlDescriptor(
            id: id, title: "Morning", behavior: .button, icon: .systemSymbol("sunrise"),
            isAvailable: false, unavailableReason: "Shortcut is unavailable", isDestructive: false,
            supportsStatus: false, supportsSecondaryInformation: false
        )
        let source = IntegrationCatalogSource([initial])
        let boundary = AuthenticationResultGate()
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            catalogProvider: await source.provider,
            router: router,
            pairingCode: "ABCDEFGH2345",
            authenticationResultSender: { try await boundary.send($0) }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let paired = try await RemoteHostTestClient.connect(to: endpoint)
        try await paired.pair(code: "ABCDEFGH2345")
        let identity = try await paired.pairingIdentity()

        await boundary.suspendNextAuthenticationResult()
        let reconnecting = try await RemoteHostTestClient.connect(to: endpoint, deviceID: identity.deviceID)
        let authentication = Task { try await reconnecting.authenticate(credential: identity.credential) }
        await boundary.waitUntilSuspended()
        await source.set([changed])
        #expect(try await host.refreshCatalogForTesting()?.revision == 2)

        await boundary.open()
        #expect(try await authentication.value == .authenticated)
        #expect(await reconnecting.authenticatedCatalogRevision == 1)
        #expect(try await reconnecting.nextMessage() == .catalogChanged(revision: 2))
    }

    @Test(.timeLimit(.minutes(1)))
    func pairingCommitRevisionAdvanceInvalidatesOnceAndLeavesSessionUsable() async throws {
        let id = RemoteControlID(kind: .shortcut, value: "Morning")
        let initial = RemoteControlDescriptor(
            id: id, title: "Morning", behavior: .button, icon: .systemSymbol("sunrise"),
            isAvailable: true, unavailableReason: nil, isDestructive: false,
            supportsStatus: false, supportsSecondaryInformation: false
        )
        let changed = RemoteControlDescriptor(
            id: id, title: "Morning", behavior: .button, icon: .systemSymbol("sunrise"),
            isAvailable: false, unavailableReason: "Shortcut is unavailable", isDestructive: false,
            supportsStatus: false, supportsSecondaryInformation: false
        )
        let source = IntegrationCatalogSource([initial])
        let boundary = AuthenticationResultGate()
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            catalogProvider: await source.provider,
            router: router,
            pairingCode: "ABCDEFGH2345",
            authenticationResultSender: { try await boundary.send($0) }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        let prepared = try await client.preparePairing(code: "ABCDEFGH2345")
        #expect(prepared.catalogRevision == 1)

        await boundary.suspendNextAuthenticationResult()
        try await client.sendTransaction(.pairingCommit(.init(transactionID: prepared.transactionID)))
        let commit = Task { try await client.receiveTransactionStatus() }
        await boundary.waitUntilSuspended()
        await source.set([changed])
        #expect(try await host.refreshCatalogForTesting()?.revision == 2)

        await boundary.open()
        #expect(try await commit.value.state == .committed)
        #expect(try await client.nextMessage() == .catalogChanged(revision: 2))
        #expect(try await client.catalogSnapshot() == .init(revision: 2, controls: [changed]))
        #expect(await host.authenticatedSessionCountForTesting() == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func revocationWhileAuthenticationResultIsSuspendedCannotSendSuccess() async throws {
        let boundary = AuthenticationResultGate()
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            authenticationResultSender: { try await boundary.send($0) }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let paired = try await RemoteHostTestClient.connect(to: endpoint)
        try await paired.pair(code: "ABCDEFGH2345")
        let identity = try await paired.pairingIdentity()

        await boundary.suspendNextAuthenticationResult()
        let reconnecting = try await RemoteHostTestClient.connect(
            to: endpoint,
            deviceID: identity.deviceID
        )
        let authentication = Task {
            try await reconnecting.authenticate(credential: identity.credential)
        }
        await boundary.waitUntilSuspended()
        try await host.revoke(deviceID: identity.deviceID)
        await boundary.open()

        await #expect(throws: (any Error).self) { try await authentication.value }
        #expect(await host.authenticatedSessionCountForTesting() == 0)
        #expect(try await host.pairedDevices().isEmpty)
    }

    @Test(.timeLimit(.minutes(1)))
    func revocationWhilePairingCommitResultIsSuspendedCannotConfirmCommit() async throws {
        let boundary = AuthenticationResultGate()
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            authenticationResultSender: { try await boundary.send($0) }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        let prepared = try await client.preparePairing(code: "ABCDEFGH2345")

        await boundary.suspendNextAuthenticationResult()
        try await client.sendTransaction(.pairingCommit(.init(transactionID: prepared.transactionID)))
        let confirmation = Task { try await client.receiveTransactionStatus() }
        await boundary.waitUntilSuspended()
        try await host.revoke(deviceID: await client.id)
        await boundary.open()

        await #expect(throws: (any Error).self) { try await confirmation.value }
        #expect(await host.authenticatedSessionCountForTesting() == 0)
        #expect(try await host.pairedDevices().isEmpty)
    }

    @Test(.timeLimit(.minutes(1)))
    func wrongPairingProofIsRejected() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)

        await #expect(throws: RemoteProtocolError.self) {
            try await client.pair(code: "ZZZZZZZZZZZZ")
        }
        #expect(try await host.pairedDevices().isEmpty)
    }

    @Test(.timeLimit(.minutes(1)))
    func liveRevocationIsAuthenticatedBeforeSessionCloses() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: "ABCDEFGH2345")
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let client = try await RemoteHostTestClient.connect(to: endpoint)
        try await client.pair(code: "ABCDEFGH2345")
        let device = try #require(try await host.pairedDevices().first)

        try await host.revoke(deviceID: device.id)

        #expect(try await client.nextMessage() == .credentialRevoked)
        #expect(try await host.pairedDevices().isEmpty)
    }

    @Test(.timeLimit(.minutes(1)))
    func ordinaryAuthenticationDuringRevocationCannotClearOfflineVerifier() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let gate = RemoteHostTestGate()
        let boundary = AuthenticationResultBoundaryRecorder()
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            revocationPrepared: { await gate.wait() },
            authenticationResultSender: { try await boundary.send($0) },
            finalizeRepairObserver: { _ in boundary.recordFinalized() }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let pairedClient = try await RemoteHostTestClient.connect(to: endpoint)
        try await pairedClient.pair(code: "ABCDEFGH2345")
        let identity = try await pairedClient.pairingIdentity()
        boundary.reset()

        let revocation = Task { try await host.revoke(deviceID: identity.deviceID) }
        await gate.waitUntilEntered()
        // The paused revocation has not evicted live sessions yet, so only the pairing session counts.
        #expect(await host.authenticatedSessionCountForTesting() == 1)
        let ordinaryClient = try await RemoteHostTestClient.connect(
            to: endpoint,
            deviceID: identity.deviceID
        )
        #expect(try await ordinaryClient.authenticate(credential: identity.credential) == .revoked)
        #expect(boundary.events.isEmpty)
        // The rejected ordinary authentication adds no session.
        #expect(await host.authenticatedSessionCountForTesting() == 1)

        await gate.open()
        try await revocation.value
        #expect(try await host.pairedDevices().isEmpty)

        let offlineClient = try await RemoteHostTestClient.connect(
            to: endpoint,
            deviceID: identity.deviceID
        )
        #expect(try await offlineClient.authenticate(credential: identity.credential) == .revoked)
    }

    @Test(.timeLimit(.minutes(1)))
    func repairCommitConfirmationFailureRetainsCommittedCredentialAndVerifier() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let boundary = AuthenticationResultBoundaryRecorder()
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            authenticationResultSender: { try await boundary.send($0) },
            finalizeRepairObserver: { _ in boundary.recordFinalized() }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let originalClient = try await RemoteHostTestClient.connect(to: endpoint)
        try await originalClient.pair(code: "ABCDEFGH2345")
        let original = try await originalClient.pairingIdentity()
        try await host.revokePreservingCredentialForTesting(deviceID: original.deviceID)
        _ = await host.startPairing()
        boundary.reset()
        let repairClient = try await RemoteHostTestClient.connect(to: endpoint, deviceID: original.deviceID)
        let prepared = try await repairClient.preparePairing(code: "ABCDEFGH2345")
        boundary.failNextSend()
        try await repairClient.sendTransaction(.pairingCommit(.init(transactionID: prepared.transactionID)))

        await #expect(throws: (any Error).self) {
            _ = try await repairClient.receiveTransactionStatus()
        }

        let committed = try #require(try await host.pairedDevices().first)
        #expect(committed.credential != original.credential)
        #expect(await host.isRevokedForTesting(deviceID: original.deviceID) == false)
        #expect(try await host.revocationVerifierForTesting(deviceID: original.deviceID) == RemoteHandshakeCrypto.revocationVerifier(credential: original.credential))
        #expect(boundary.events == [.sendInvoked])

        let recovery = try await RemoteHostTestClient.connect(to: endpoint, deviceID: original.deviceID)
        #expect(try await recovery.authenticate(credential: committed.credential) == .authenticated)
        try await recovery.sendTransaction(.pairingCommit(.init(transactionID: prepared.transactionID)))
        #expect(try await recovery.receiveTransactionStatus().state == .committed)
        #expect(try await host.revocationVerifierForTesting(deviceID: original.deviceID) == nil)
        try await recovery.sendTransaction(.pairingStatusRequest(.init(transactionID: prepared.transactionID)))
        #expect(try await recovery.receiveTransactionStatus().state == .committed)
    }

    @Test(.timeLimit(.minutes(1)))
    func successfulRepairClearsVerifierOnlyAfterCommitConfirmation() async throws {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let boundary = AuthenticationResultBoundaryRecorder()
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: "ABCDEFGH2345",
            authenticationResultSender: { try await boundary.send($0) },
            finalizeRepairObserver: { _ in boundary.recordFinalized() }
        )
        let endpoint = try await host.startForTesting(port: 0)
        defer { Task { await host.stop() } }
        let originalClient = try await RemoteHostTestClient.connect(to: endpoint)
        try await originalClient.pair(code: "ABCDEFGH2345")
        let original = try await originalClient.pairingIdentity()
        try await host.revokePreservingCredentialForTesting(deviceID: original.deviceID)
        _ = await host.startPairing()
        boundary.reset()
        let repairClient = try await RemoteHostTestClient.connect(to: endpoint, deviceID: original.deviceID)

        try await repairClient.pair(code: "ABCDEFGH2345")
        await boundary.waitUntilFinalized()

        let repaired = try #require(try await host.pairedDevices().first)
        #expect(repaired.credential != original.credential)
        #expect(await host.isRevokedForTesting(deviceID: original.deviceID) == false)
        #expect(try await host.revocationVerifierForTesting(deviceID: original.deviceID) == nil)
        #expect(boundary.events == [.sendInvoked, .sendReturned, .finalized])
    }

}

private actor SystemMonitorStreamProbe {
    private var wasCancelled = false
    private var cancellationWaiters: [CheckedContinuation<Void, Never>] = []

    func recordCancellation() {
        guard wasCancelled == false else { return }
        wasCancelled = true
        let waiters = cancellationWaiters
        cancellationWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    func waitForCancellation() async {
        guard wasCancelled == false else { return }
        await withCheckedContinuation { continuation in
            cancellationWaiters.append(continuation)
        }
    }
}

private actor IntegrationCatalogSource {
    private var controls: [RemoteControlDescriptor]

    init(_ controls: [RemoteControlDescriptor]) { self.controls = controls }

    var provider: RemoteCatalogProvider {
        RemoteCatalogProvider(
            catalog: { [weak self] in await self?.controls ?? [] },
            status: { id, revision in
                RemoteControlStatus(
                    id: id,
                    isAvailable: true,
                    unavailableReason: nil,
                    isOn: nil,
                    secondaryInformation: nil,
                    isProcessing: false,
                    revision: revision,
                    updatedAt: .now
                )
            }
        )
    }

    func set(_ controls: [RemoteControlDescriptor]) { self.controls = controls }
}

private actor AuthenticationResultGate {
    private var shouldSuspend = false
    private var isOpen = false
    private var didSuspend = false
    private var enteredWaiters: [CheckedContinuation<Void, Never>] = []
    private var openWaiters: [CheckedContinuation<Void, Never>] = []

    func suspendNextAuthenticationResult() {
        shouldSuspend = true
        isOpen = false
        didSuspend = false
    }

    func waitUntilSuspended() async {
        guard didSuspend == false else { return }
        await withCheckedContinuation { enteredWaiters.append($0) }
    }

    func open() {
        isOpen = true
        let waiters = openWaiters
        openWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    func send(_ operation: @escaping @Sendable () async throws -> Void) async throws {
        if shouldSuspend {
            shouldSuspend = false
            didSuspend = true
            let waiters = enteredWaiters
            enteredWaiters.removeAll()
            waiters.forEach { $0.resume() }
            if isOpen == false {
                await withCheckedContinuation { openWaiters.append($0) }
            }
        }
        try await operation()
    }
}

private enum AuthenticationResultSendFailure: Swift.Error { case injected }
private enum RevocationBoundaryFailure: Swift.Error { case injected }

private enum AuthenticationBoundaryEvent: Equatable {
    case sendInvoked
    case sendReturned
    case finalized
}

private final class AuthenticationResultBoundaryRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedEvents: [AuthenticationBoundaryEvent] = []
    private var shouldFail = false
    private var finalizeWaiters: [CheckedContinuation<Void, Never>] = []

    var events: [AuthenticationBoundaryEvent] { lock.withLock { recordedEvents } }

    func reset() {
        lock.withLock {
            recordedEvents = []
            shouldFail = false
        }
    }

    func failNextSend() { lock.withLock { shouldFail = true } }

    func send(_ operation: @escaping @Sendable () async throws -> Void) async throws {
        let fails = lock.withLock { () -> Bool in
            recordedEvents.append(.sendInvoked)
            defer { shouldFail = false }
            return shouldFail
        }
        if fails { throw AuthenticationResultSendFailure.injected }
        try await operation()
        lock.withLock { recordedEvents.append(.sendReturned) }
    }

    func recordFinalized() {
        let waiters = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            recordedEvents.append(.finalized)
            defer { finalizeWaiters = [] }
            return finalizeWaiters
        }
        for waiter in waiters { waiter.resume() }
    }

    func waitUntilFinalized() async {
        if lock.withLock({ recordedEvents.contains(.finalized) }) { return }
        await withCheckedContinuation { continuation in
            let alreadyFinalized = lock.withLock { () -> Bool in
                guard recordedEvents.contains(.finalized) == false else { return true }
                finalizeWaiters.append(continuation)
                return false
            }
            if alreadyFinalized { continuation.resume() }
        }
    }
}

private final class AuthenticationInvocationRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var invocations = 0

    var count: Int { lock.withLock { invocations } }

    func record() { lock.withLock { invocations += 1 } }
    func reset() { lock.withLock { invocations = 0 } }
}

private actor RemoteConditionalHostTestGate {
    private var enabled = false
    private var entered = false
    private var isOpen = false
    private var waiter: CheckedContinuation<Void, Never>?
    private var enteredWaiter: CheckedContinuation<Void, Never>?
    private var lifecycleCompleted = false
    private var lifecycleCompletionWaiter: CheckedContinuation<Void, Never>?

    func enable() { enabled = true }

    func waitIfEnabled() async {
        guard enabled else { return }
        entered = true
        enteredWaiter?.resume()
        enteredWaiter = nil
        guard isOpen == false else { return }
        await withCheckedContinuation { waiter = $0 }
    }

    func waitUntilEntered() async {
        guard entered == false else { return }
        await withCheckedContinuation { enteredWaiter = $0 }
    }

    func open() {
        isOpen = true
        waiter?.resume()
        waiter = nil
    }

    func recordLifecycleCompleted() {
        guard enabled else { return }
        lifecycleCompleted = true
        lifecycleCompletionWaiter?.resume()
        lifecycleCompletionWaiter = nil
    }

    func waitUntilLifecycleCompleted() async {
        guard lifecycleCompleted == false else { return }
        await withCheckedContinuation { lifecycleCompletionWaiter = $0 }
    }
}

private actor RemoteHostTestGate {
    private var isOpen = false
    private var entered = false
    private var waiter: CheckedContinuation<Void, Never>?
    private var enteredWaiter: CheckedContinuation<Void, Never>?

    func wait() async {
        entered = true
        enteredWaiter?.resume()
        enteredWaiter = nil
        guard isOpen == false else { return }
        await withCheckedContinuation { waiter = $0 }
    }

    func waitUntilEntered() async {
        guard entered == false else { return }
        await withCheckedContinuation { enteredWaiter = $0 }
    }

    func open() {
        isOpen = true
        waiter?.resume()
        waiter = nil
    }
}
