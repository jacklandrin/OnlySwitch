import Foundation
import ComposableArchitecture
import CryptoKit
import Network
import RemoteCore
import RemoteTransport
import Testing
import UIKit
@testable import OnlyRemoteFeature

@Suite(.serialized)
struct RemoteConnectionClientTests {
    private let firstMac = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let secondMac = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    @Test func discoveryLifecycleFailuresAreSanitizedValues() {
        #expect(
            DiscoveryEvent.waiting(.localNetworkAccessNeeded)
                == .waiting(.localNetworkAccessNeeded)
        )
        #expect(
            DiscoveryEvent.failed(.browserUnavailable)
                != .failed(.networkUnavailable)
        )
    }

    @Test func localNetworkPolicyDenialIsClassifiedWithoutExposingNWError() {
        #expect(
            RemoteConnectionRuntime.discoveryFailure(for: .posix(.EPERM))
                == .localNetworkAccessNeeded
        )
    }

    @Test func bonjourPolicyDenialIsClassifiedAsLocalNetworkAccessNeeded() {
        #expect(
            RemoteConnectionRuntime.discoveryFailure(for: .dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied)))
                == .localNetworkAccessNeeded
        )
        #expect(
            RemoteConnectionRuntime.discoveryFailure(for: .dns(DNSServiceErrorType(kDNSServiceErr_Unknown)))
                == .browserUnavailable
        )
    }

    @Test func offlineDiscoveryErrorIsClassifiedAsNetworkUnavailable() {
        #expect(
            RemoteConnectionRuntime.discoveryFailure(for: .posix(.ENETDOWN))
                == .networkUnavailable
        )
    }

    @Test func unknownBrowserErrorIsClassifiedWithoutExposingNWError() {
        #expect(
            RemoteConnectionRuntime.discoveryFailure(for: .posix(.EIO))
                == .browserUnavailable
        )
    }

    @Test func recoverableDiscoveryWaitingRestartsTheBrowser() {
        #expect(RemoteConnectionRuntime.shouldRestartBrowser(after: .networkUnavailable, failureCount: 0))
        #expect(RemoteConnectionRuntime.shouldRestartBrowser(after: .browserUnavailable, failureCount: 0))
        #expect(RemoteConnectionRuntime.shouldRestartBrowser(after: .localNetworkAccessNeeded, failureCount: 0))
        #expect(!RemoteConnectionRuntime.shouldRestartBrowser(after: .localNetworkAccessNeeded, failureCount: 1))
    }

    @Test func reviewDemoUsesCanonicalMacsAuthenticatedStudioAndDemoOnlyEvents() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)

        var discovery = connection.discover().makeAsyncIterator()
        let studioEvent = try #require(await discovery.next())
        let travelEvent = try #require(await discovery.next())
        guard case let .added(studio) = studioEvent,
              case let .added(travel) = travelEvent else {
            Issue.record("Demo discovery must emit the two synthetic Macs as discovery events.")
            return
        }
        #expect(studio.id == RemoteReviewDemoRuntime.studioMacID)
        #expect(studio.displayName == "Studio")
        #expect(travel.id == RemoteReviewDemoRuntime.travelMacID)
        #expect(travel.displayName == "Travel")

        let snapshot = await connection.snapshot()
        let sessionID = try #require(snapshot.authenticatedSessionID)
        #expect(snapshot.selectedMacID == RemoteReviewDemoRuntime.studioMacID)
        #expect(snapshot.authenticatedMacID == RemoteReviewDemoRuntime.studioMacID)

        let eventTask = Task { () -> [RemoteConnectionEvent?] in
            var events = connection.events().makeAsyncIterator()
            return [await events.next(), await events.next()]
        }
        await Task.yield()

        let request = RemoteActionRequest(
            requestID: UUID(uuidString: "00000000-0000-0000-0000-00000000D101")!,
            controlID: .darkMode,
            action: .setState(true)
        )
        let result = try await connection.send(.init(
            macID: RemoteReviewDemoRuntime.studioMacID,
            sessionID: sessionID,
            request: request
        ))
        let received = await eventTask.value
        guard case let .success(updatedStatus?) = result.result else {
            Issue.record("Demo Dark Mode action must return its authoritative updated status.")
            return
        }

        #expect(result.requestID == request.requestID)
        #expect(updatedStatus.id == .darkMode)
        #expect(updatedStatus.isOn == true)
        #expect(received == [
            .action(RemoteReviewDemoRuntime.studioMacID, result),
            .status(RemoteReviewDemoRuntime.studioMacID, updatedStatus)
        ])
    }

    @Test func reviewDemoResetRestoresTheCanonicalPairingPath() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)
        var discovery = connection.discover().makeAsyncIterator()
        let studioEvent = try #require(await discovery.next())
        guard case let .added(studio) = studioEvent else {
            Issue.record("Demo discovery must emit Studio as an added event.")
            return
        }

        let prepared = try await connection.preparePairing(
            studio,
            RemoteReviewDemoRuntime.pairingCode,
            "App Review"
        )
        #expect(prepared.mac.id == RemoteReviewDemoRuntime.studioMacID)
        #expect(try await connection.finalizePairing(prepared.transactionID).id == RemoteReviewDemoRuntime.studioMacID)

        await runtime.reset()
        await #expect(throws: RemoteProtocolError.self) {
            try await connection.preparePairing(studio, "WRONG-CODE", "App Review")
        }
        let resetPrepared = try await connection.preparePairing(
            studio,
            RemoteReviewDemoRuntime.pairingCode,
            "App Review"
        )
        #expect(resetPrepared.mac.id == RemoteReviewDemoRuntime.studioMacID)
    }

    @Test func catalogRejectsEmptyControlIdentifier() {
        let descriptor = RemoteControlDescriptor(
            id: .init(kind: .builtIn, value: ""),
            title: "Mute",
            behavior: .switch,
            icon: .systemSymbol("speaker.slash"),
            isAvailable: true,
            unavailableReason: nil,
            isDestructive: false,
            supportsStatus: true,
            supportsSecondaryInformation: false
        )

        #expect(throws: RemoteProtocolError.self) {
            try RemoteConnectionRuntime.validateCatalog(.init(revision: 1, controls: [descriptor]), minimumRevision: 1)
        }
    }

    @Test func catalogRejectsOversizedUTF8ControlIdentifier() {
        let descriptor = RemoteControlDescriptor(
            id: .init(kind: .shortcut, value: String(repeating: "é", count: 257)),
            title: "Shortcut",
            behavior: .button,
            icon: .systemSymbol("command"),
            isAvailable: true,
            unavailableReason: nil,
            isDestructive: false,
            supportsStatus: false,
            supportsSecondaryInformation: false
        )

        #expect(throws: RemoteProtocolError.self) {
            try RemoteConnectionRuntime.validateCatalog(.init(revision: 1, controls: [descriptor]), minimumRevision: 1)
        }
    }

    @Test func selectingMacClosesPreviousSessionBeforeConnectingNewOne() async {
        let recorder = ConnectionOperationRecorder()
        let coordinator = RemoteConnectionCoordinator(
            connect: { await recorder.record(.connect($0.id)) },
            disconnect: { await recorder.record(.disconnect($0)) }
        )

        await coordinator.select(.init(id: firstMac, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false))
        await coordinator.select(.init(id: secondMac, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false))

        #expect(await recorder.events == [.connect(firstMac), .disconnect(firstMac), .connect(secondMac)])
    }

    @Test func selectingNilDisconnectsAndDoesNotReconnect() async {
        let recorder = ConnectionOperationRecorder()
        let coordinator = RemoteConnectionCoordinator(
            connect: { await recorder.record(.connect($0.id)) },
            disconnect: { await recorder.record(.disconnect($0)) }
        )
        await coordinator.select(.init(id: firstMac, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false))

        await coordinator.select(nil)

        #expect(await recorder.events == [.connect(firstMac), .disconnect(firstMac)])
    }

    @Test func concurrentSelectionsRemainStrictlyFIFO() async {
        let recorder = ConnectionOperationRecorder()
        let gate = OperationGate()
        let secondID = secondMac
        let coordinator = RemoteConnectionCoordinator(
            connect: { mac in
                if mac.id == secondID, await gate.opened == false {
                    await recorder.record(.connectBeforePreviousFinished)
                }
                await recorder.record(.connect(mac.id))
                if mac.id == firstMac { await gate.wait() }
            },
            disconnect: { await recorder.record(.disconnect($0)) }
        )
        let first = PairedMac(id: firstMac, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        let second = PairedMac(id: secondMac, displayName: "Laptop", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)

        let firstSelection = Task { await coordinator.select(first) }
        await gate.waitUntilEntered()
        let secondSelection = Task { await coordinator.select(second) }
        await Task.yield()

        #expect(await recorder.events == [.connect(firstMac)])
        await gate.open()
        await firstSelection.value
        await secondSelection.value
        #expect(await recorder.events == [.connect(firstMac), .disconnect(firstMac), .connect(secondMac)])
    }

    @Test func localMutationFIFOForgetThenPairLeavesPairCommitted() async throws {
        let macID = firstMac
        let persistence = RemotePersistenceClient.inMemory()
        let original = PairedMac(id: macID, displayName: "Old", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        let repaired = PairedMac(id: macID, displayName: "New", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        try await persistence.commitPairing(original)
        let coordinator = RemoteLocalStateMutationCoordinator()
        let gate = OperationGate()

        let forget = Task {
            try await coordinator.run {
                try await persistence.markMacTombstoned(macID)
                await gate.wait()
                try await persistence.forgetMac(macID)
            }
        }
        await gate.waitUntilEntered()
        let pair = Task {
            try await coordinator.run { try await persistence.commitPairing(repaired) }
        }
        await Task.yield()
        await gate.open()
        try await forget.value
        try await pair.value

        #expect(try await persistence.loadPairedMacs() == [repaired])
        #expect(await persistence.isMacTombstoned(macID) == false)
    }

    @Test func localMutationFIFOPairThenForgetLeavesMacTombstoned() async throws {
        let macID = firstMac
        let persistence = RemotePersistenceClient.inMemory()
        let paired = PairedMac(id: macID, displayName: "New", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
        let coordinator = RemoteLocalStateMutationCoordinator()
        let gate = OperationGate()

        let pair = Task {
            try await coordinator.run {
                await gate.wait()
                try await persistence.commitPairing(paired)
            }
        }
        await gate.waitUntilEntered()
        let forget = Task {
            try await coordinator.run {
                try await persistence.markMacTombstoned(macID)
                try await persistence.forgetMac(macID)
            }
        }
        await Task.yield()
        await gate.open()
        try await pair.value
        try await forget.value

        #expect(try await persistence.loadPairedMacs().isEmpty)
        #expect(await persistence.isMacTombstoned(macID))
    }

    @Test(.timeLimit(.minutes(1)))
    func clientPairingInteroperatesWithProductionWireProtocol() async throws {
        let macID = UUID()
        let deviceID = UUID()
        let code = "ABCDEFGH2345"
        let credential = Data(repeating: 11, count: 32)
        let (clientEvents, clientEventContinuation) = AsyncStream.makeStream(
            of: RemoteMessage.self,
            bufferingPolicy: .bufferingNewest(8)
        )
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            let first = try await io.receive()
            let client = try #require(first.plaintext)
            guard case let .clientHello(hello) = client else { throw TestProtocolError.unexpectedMessage }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .current,
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 3, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            #expect(try await io.receive().plaintext == .pairingRequest)
            let proofPacket = try await io.receive()
            guard case let .pairingProof(proof)? = proofPacket.plaintext else { throw TestProtocolError.unexpectedMessage }
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let expectedProof = try RemoteSessionCrypto.makePairingProof(
                privateKey: key,
                peerPublicKey: hello.ephemeralPublicKey,
                pairingCode: code,
                transcript: transcript
            )
            #expect(proof.proof == expectedProof)
            let pairingCrypto = try makeServerCrypto(key: key, hello: hello, credential: Data(code.utf8), transcript: transcript)
            let transactionID = UUID()
            try await io.send(.encrypted(try pairingCrypto.seal(.pairingPrepared(.init(
                transactionID: transactionID,
                macID: macID,
                credential: credential,
                catalogRevision: 1,
                expiresAt: Date().addingTimeInterval(30)
            )))))
            let sessionCrypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            let authentication = try await receiveEncrypted(io: io, crypto: sessionCrypto)
            guard case let .authenticationProof(authenticationProof) = authentication else { throw TestProtocolError.unexpectedMessage }
            #expect(RemoteHandshakeCrypto.verifyAuthenticationProof(authenticationProof.proof, credential: credential, transcript: transcript))
            #expect(try await receiveEncrypted(io: io, crypto: sessionCrypto) == .catalogRequest)
            try await io.send(.encrypted(try sessionCrypto.seal(.catalogSnapshot(revision: 1, controls: []))))
            #expect(try await receiveEncrypted(io: io, crypto: sessionCrypto) == .pairingCommit(.init(transactionID: transactionID)))
            try await io.send(.encrypted(try sessionCrypto.seal(.pairingCommitted(.init(transactionID: transactionID)))))
            #expect(try await receiveEncrypted(io: io, crypto: sessionCrypto) == .subscriptionUpdate([.darkMode]))
            let actionMessage = try await receiveEncrypted(io: io, crypto: sessionCrypto)
            guard case let .actionRequest(request) = actionMessage else { throw TestProtocolError.unexpectedMessage }
            try await io.send(.encrypted(try sessionCrypto.seal(.actionResult(.init(requestID: request.requestID, result: .success(nil))))))
            try await io.send(.encrypted(try sessionCrypto.seal(.credentialRevoked)))
            await io.cancel()
        }

        let result = try await RemoteClientSession.preparePairing(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            code: code,
            deviceID: deviceID,
            deviceName: "Test iPhone",
            event: { clientEventContinuation.yield($0) }
        )
        #expect(result.credential == credential)
        #expect(try await result.session.receiveCatalog().revision == 1)
        #expect(try await result.session.commitPairing(result.transactionID) == .committed)
        result.session.startReceiving()
        try await result.session.subscribe([.darkMode])
        let request = RemoteActionRequest(requestID: UUID(), controlID: .darkMode, action: .setState(true))
        #expect(try await result.session.send(request).requestID == request.requestID)
        try await server.value
        var eventIterator = clientEvents.makeAsyncIterator()
        var sawRevocation = false
        while let message = await eventIterator.next() {
            if message == .credentialRevoked { sawRevocation = true; break }
        }
        #expect(sawRevocation)
        clientEventContinuation.finish()
        await result.session.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func currentProtocolSessionSendsMonitorSubscriptionAndReceivesSnapshot() async throws {
        let macID = UUID()
        let deviceID = UUID()
        let credential = Data(repeating: 18, count: 32)
        let monitorSnapshot = SystemMonitorSnapshot(
            timestamp: Date(timeIntervalSince1970: 1_800_000_000),
            cpuUsage: .available(0.42)
        )
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .current,
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 8, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(
                key: key,
                hello: hello,
                credential: credential,
                transcript: transcript
            )
            guard case let .authenticationProof(proof) = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            #expect(RemoteHandshakeCrypto.verifyAuthenticationProof(
                proof.proof,
                credential: credential,
                transcript: transcript
            ))
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 3
            ))))))
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .systemMonitorSubscriptionUpdate(true))
            try await io.send(.encrypted(try crypto.seal(.systemMonitorSnapshot(monitorSnapshot))))
            await io.cancel()
        }
        let (events, eventContinuation) = AsyncStream.makeStream(of: RemoteMessage.self)
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: deviceID,
            deviceName: "Test iPad",
            event: { eventContinuation.yield($0) }
        )
        session.startReceiving()
        try await session.setSystemMonitorStreaming(true)
        var eventIterator = events.makeAsyncIterator()
        #expect(await eventIterator.next() == .systemMonitorSnapshot(monitorSnapshot))
        eventContinuation.finish()
        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [UInt16(7), 8])
    func soundMixerTabMessagesRequireProtocolEight(minor: UInt16) async throws {
        let macID = UUID()
        let credential = Data(repeating: 19, count: 32)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            if minor >= 8 {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .soundMixerSubscriptionUpdate(true))
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .soundMixerCommand(.resetAppEqualizer(id: "a")))
            }
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .soundMixerCommand(.setAppVolume(id: "a", volume: 10)))
            await io.cancel()
        }
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { _ in }
        )
        if minor >= 8 {
            try await session.setSoundMixerStreaming(true)
            try await session.sendSoundMixer(.resetAppEqualizer(id: "a"))
        } else {
            for operation in [
                { try await session.setSoundMixerStreaming(true) },
                { try await session.sendSoundMixer(.resetAppEqualizer(id: "a")) },
                { try await session.sendSoundMixer(.toggleAppOutputDevice(id: "a", deviceID: "dev")) },
            ] as [@Sendable () async throws -> Void] {
                do {
                    try await operation()
                    Issue.record("1.8-only Sound Mixer messages must not be sent to a 1.7 Mac.")
                } catch let error as RemoteProtocolError {
                    #expect(error.code == .upgradeRequired)
                }
            }
        }
        try await session.sendSoundMixer(.setAppVolume(id: "a", volume: 10))
        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [UInt16(12), 13])
    func mediaActionsRequireProtocolThirteen(minor: UInt16) async throws {
        let macID = UUID()
        let credential = Data(repeating: 23, count: 32)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let mediaRequest = RemoteActionRequest(
            requestID: UUID(uuidString: "00000000-0000-0000-0000-000000000D13")!,
            controlID: .radioPlayer,
            action: .media(.next)
        )
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            if minor >= 13 {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .actionRequest(mediaRequest))
                try await io.send(.encrypted(try crypto.seal(.actionResult(.init(
                    requestID: mediaRequest.requestID,
                    result: .success(nil)
                )))))
            }
            // A 1.12 Mac must never see the media request: the next message is the subscription.
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .subscriptionUpdate([.radioPlayer]))
            await io.cancel()
        }
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { _ in }
        )
        if minor >= 13 {
            session.startReceiving()   // responses are resolved by the receive loop
            let result = try await session.send(mediaRequest)
            #expect(result.requestID == mediaRequest.requestID)
        } else {
            do {
                _ = try await session.send(mediaRequest)
                Issue.record("1.13-only media actions must not be sent to a 1.12 Mac.")
            } catch let error as RemoteProtocolError {
                #expect(error.code == .upgradeRequired)
            }
        }
        try await session.subscribe([.radioPlayer])
        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func connectingNoLongerRequestsALegacySoundMixerSnapshot() async throws {
        let macID = UUID()
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 71, count: 32),
            stayConnected: true
        )
        defer { server.cancel() }
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )

        try await runtime.setSoundMixerStreaming(true)
        var messages = await server.receivedMessages
        for _ in 0 ..< 200 where messages.contains(.soundMixerSubscriptionUpdate(true)) == false {
            try await Task.sleep(for: .milliseconds(10))
            messages = await server.receivedMessages
        }

        #expect(messages.contains(.soundMixerSubscriptionUpdate(true)))
        #expect(messages.contains(.soundMixerSnapshotRequest) == false)
        await runtime.setForegrounded(false)
    }

    @Test func reviewDemoStreamsAndUpdatesSoundMixer() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let eventTask = Task { () -> [RemoteConnectionEvent?] in
            var events = connection.events().makeAsyncIterator()
            return [await events.next(), await events.next()]
        }
        await Task.yield()

        try await connection.setSoundMixerStreaming(true)
        try await connection.sendSoundMixer(.setAppVolume(id: "com.apple.Music", volume: 25))
        let received = await eventTask.value

        guard case let .soundMixer(macID, initial)? = received.first,
              case let .soundMixer(_, updated)? = received.last else {
            Issue.record("Demo Sound Mixer streaming must publish snapshots.")
            return
        }
        #expect(macID == RemoteReviewDemoRuntime.studioMacID)
        #expect(initial.apps.count == 2)
        #expect(initial.outputDevices.count == 2)
        #expect(initial.apps.first?.equalizer != nil)
        #expect(updated.revision > initial.revision)
        #expect(updated.apps.first { $0.id == "com.apple.Music" }?.volume == 25)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [UInt16(7), 8])
    func brightnessMessagesRequireProtocolEight(minor: UInt16) async throws {
        let macID = UUID()
        let credential = Data(repeating: 21, count: 32)
        let brightness = RemoteBrightnessSnapshot(revision: 4, displays: [
            .init(id: 1, name: "Built-in Retina Display", control: .native, level: 0.6, hasError: false),
        ])
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            if minor >= 8 {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .brightnessSubscriptionUpdate(true))
                try await io.send(.encrypted(try crypto.seal(.brightnessSnapshot(brightness))))
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .brightnessCommand(.setLevel(displayID: 1, level: 0.3)))
            } else {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .catalogRequest)
            }
            await io.cancel()
        }
        let (events, eventContinuation) = AsyncStream.makeStream(of: RemoteMessage.self)
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { eventContinuation.yield($0) }
        )
        session.startReceiving()
        if minor >= 8 {
            try await session.setBrightnessStreaming(true)
            var eventIterator = events.makeAsyncIterator()
            #expect(await eventIterator.next() == .brightnessSnapshot(brightness))
            try await session.sendBrightness(.setLevel(displayID: 1, level: 0.3))
        } else {
            for operation in [
                { try await session.setBrightnessStreaming(true) },
                { try await session.sendBrightness(.setLevel(displayID: 1, level: 0.3)) },
            ] as [@Sendable () async throws -> Void] {
                do {
                    try await operation()
                    Issue.record("Brightness messages must not be sent to a 1.7 Mac.")
                } catch let error as RemoteProtocolError {
                    #expect(error.code == .upgradeRequired)
                }
            }
            try await session.requestCatalog()
        }
        eventContinuation.finish()
        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [UInt16(14), 15])
    func menuBarSpacingMessagesRequireProtocolFifteen(minor: UInt16) async throws {
        let macID = UUID()
        let credential = Data(repeating: 26, count: 32)
        let spacing = RemoteMenuBarSpacingSnapshot.fixture(revision: 4, spacing: 8, apps: [
            .init(id: "craft|2|20", name: "Craft", hasDockIcon: true, isPending: true),
        ])
        let commands: [RemoteMenuBarSpacingCommand] = [
            .setSpacing(8), .reset, .refreshApps, .apply(appIDs: ["craft|2|20"]),
        ]
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            if minor >= 15 {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .menuBarSpacingSubscriptionUpdate(true))
                try await io.send(.encrypted(try crypto.seal(.menuBarSpacingSnapshot(spacing))))
                for command in commands {
                    #expect(try await receiveEncrypted(io: io, crypto: crypto) == .menuBarSpacingCommand(command))
                }
            } else {
                // A 1.14 Mac closes the session on an unknown message: the next one must be the catalog request.
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .catalogRequest)
            }
            await io.cancel()
        }
        let (events, eventContinuation) = AsyncStream.makeStream(of: RemoteMessage.self)
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { eventContinuation.yield($0) }
        )
        session.startReceiving()
        if minor >= 15 {
            try await session.setMenuBarSpacingStreaming(true)
            var eventIterator = events.makeAsyncIterator()
            #expect(await eventIterator.next() == .menuBarSpacingSnapshot(spacing))
            for command in commands { try await session.sendMenuBarSpacing(command) }
        } else {
            var operations: [@Sendable () async throws -> Void] = [
                { try await session.setMenuBarSpacingStreaming(true) },
                { try await session.setMenuBarSpacingStreaming(false) },
            ]
            for command in commands {
                operations.append { try await session.sendMenuBarSpacing(command) }
            }
            for operation in operations {
                do {
                    try await operation()
                    Issue.record("Menu Bar Spacing messages must not be sent to a 1.14 Mac.")
                } catch let error as RemoteProtocolError {
                    #expect(error.code == .upgradeRequired)
                }
            }
            try await session.requestCatalog()
        }
        eventContinuation.finish()
        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [UInt16(15), 16])
    func homeAssistantMessagesRequireProtocolSixteen(minor: UInt16) async throws {
        let macID = UUID()
        let credential = Data(repeating: 26, count: 32)
        let subscription = RemoteHomeAssistantSubscription(id: UUID(), scope: .all(and: ["light.desk_lamp"]))
        let snapshot = RemoteHomeAssistantSnapshot(subscriptionID: subscription.id, status: .connected, entities: RemoteHomeAssistantEntity.home)
        let actions: [RemoteHomeAssistantCommand.Action] = [.turnOn, .run, .setBrightness(percent: 40, isFinal: false)]
        let commands = actions.map { RemoteHomeAssistantCommand(requestID: UUID(), entityID: "light.desk_lamp", action: $0) }
        let result = RemoteHomeAssistantCommandResult(requestID: commands[0].requestID, failure: .rejected)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            if minor >= 16 {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .homeAssistantSubscriptionUpdate(subscription))
                try await io.send(.encrypted(try crypto.seal(.homeAssistantSnapshot(snapshot))))
                for command in commands {
                    #expect(try await receiveEncrypted(io: io, crypto: crypto) == .homeAssistantCommand(command))
                }
                try await io.send(.encrypted(try crypto.seal(.homeAssistantCommandResult(result))))
            } else {
                // A 1.15 Mac closes the session on an unknown message: the next one must be the catalog request.
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .catalogRequest)
            }
            await io.cancel()
        }
        let (events, eventContinuation) = AsyncStream.makeStream(of: RemoteMessage.self)
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { eventContinuation.yield($0) }
        )
        session.startReceiving()
        if minor >= 16 {
            try await session.setHomeAssistantSubscription(subscription)
            var eventIterator = events.makeAsyncIterator()
            #expect(await eventIterator.next() == .homeAssistantSnapshot(snapshot))
            for command in commands { try await session.sendHomeAssistant(command) }
            #expect(await eventIterator.next() == .homeAssistantCommandResult(result))
        } else {
            var operations: [@Sendable () async throws -> Void] = [
                { try await session.setHomeAssistantSubscription(subscription) },
                { try await session.setHomeAssistantSubscription(.init(id: UUID(), scope: .none)) },
            ]
            for command in commands {
                operations.append { try await session.sendHomeAssistant(command) }
            }
            for operation in operations {
                do {
                    try await operation()
                    Issue.record("Home Assistant messages must not be sent to a 1.15 Mac.")
                } catch let error as RemoteProtocolError {
                    #expect(error.code == .upgradeRequired)
                }
            }
            try await session.requestCatalog()
        }
        eventContinuation.finish()
        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [UInt16(11), 12])
    func trackpadMessagesRequireProtocolTwelve(minor: UInt16) async throws {
        let macID = UUID()
        let credential = Data(repeating: 23, count: 32)
        let status = RemoteTrackpadStatus(accessibilityGranted: true)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            if minor >= 12 {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .trackpadStatusRequest(prompt: true))
                try await io.send(.encrypted(try crypto.seal(.trackpadStatus(status))))
                // The client sanitizes before sending: the NaN move is dropped and the click count clamped.
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .trackpadEvents([
                    .click(button: .left, count: 3),
                ]))
            }
            // An empty (fully sanitized-away) batch is never written, so the catalog request comes next.
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .catalogRequest)
            await io.cancel()
        }
        let (events, eventContinuation) = AsyncStream.makeStream(of: RemoteMessage.self)
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { eventContinuation.yield($0) }
        )
        session.startReceiving()
        if minor >= 12 {
            try await session.requestTrackpadStatus(prompt: true)
            var eventIterator = events.makeAsyncIterator()
            #expect(await eventIterator.next() == .trackpadStatus(status))
            try await session.sendTrackpad([.move(dx: .nan, dy: 0), .click(button: .left, count: 7)])
            try await session.sendTrackpad([.move(dx: .infinity, dy: 1)])
        } else {
            for operation in [
                { try await session.requestTrackpadStatus(prompt: true) },
                { try await session.sendTrackpad([.move(dx: 1, dy: 1)]) },
            ] as [@Sendable () async throws -> Void] {
                do {
                    try await operation()
                    Issue.record("Trackpad messages must not be sent to a 1.11 Mac.")
                } catch let error as RemoteProtocolError {
                    #expect(error.code == .upgradeRequired)
                }
            }
        }
        try await session.requestCatalog()
        eventContinuation.finish()
        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [UInt16(13), 14])
    func skywalkVoiceIsGatedByVersion(minor: UInt16) async throws {
        let macID = UUID()
        let credential = Data(repeating: 23, count: 32)
        let begin = RemoteSkywalkVoiceMessage(utteranceID: UUID(), content: .begin)
        let audio = RemoteSkywalkVoiceMessage(utteranceID: begin.utteranceID, content: .audio(Data([1, 0, 255, 127])))
        let status = RemoteSkywalkVoiceStatus(utteranceID: begin.utteranceID, state: .listening)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            if minor >= 14 {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .skywalkVoice(begin))
                try await io.send(.encrypted(try crypto.seal(.skywalkVoiceStatus(status))))
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .skywalkVoice(audio))
            }
            // An unknown message would close the session of an older Mac, so nothing was sent to it.
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .catalogRequest)
            await io.cancel()
        }
        let (events, eventContinuation) = AsyncStream.makeStream(of: RemoteMessage.self)
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { eventContinuation.yield($0) }
        )
        session.startReceiving()
        if minor >= 14 {
            try await session.sendSkywalkVoice(begin)
            var eventIterator = events.makeAsyncIterator()
            #expect(await eventIterator.next() == .skywalkVoiceStatus(status))
            try await session.sendSkywalkVoice(audio)
        } else {
            for message in [begin, audio] {
                let error = await #expect(throws: RemoteProtocolError.self) { try await session.sendSkywalkVoice(message) }
                #expect(error?.code == .upgradeRequired)
            }
        }
        try await session.requestCatalog()
        eventContinuation.finish()
        try await server.value
        await session.close()
    }

    @Test func runtimeSkywalkVoiceFailsWhenOffline() async {
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        let error = await #expect(throws: RemoteProtocolError.self) {
            try await runtime.sendSkywalkVoice(.init(utteranceID: UUID(), content: .begin))
        }
        #expect(error?.code == .authenticationFailed)
    }

    @Test(.timeLimit(.minutes(1)))
    func runtimeMapsSkywalkStatusesToConnectionEvents() async throws {
        let macID = UUID(), utteranceID = UUID()
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 73, count: 32),
            stayConnected: true,
            skywalkStateOnBegin: .failed(.locked)
        )
        defer { server.cancel() }
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        let eventTask = Task { () -> RemoteConnectionEvent? in
            for await event in runtime.makeConnectionEventStream() {
                if case .skywalkVoice = event { return event }
            }
            return nil
        }
        defer { eventTask.cancel() }
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )

        try await runtime.sendSkywalkVoice(.init(utteranceID: utteranceID, content: .begin))

        #expect(await eventTask.value == .skywalkVoice(macID, .init(utteranceID: utteranceID, state: .failed(.locked))))
        await runtime.setForegrounded(false)
    }

    @Test func reviewDemoIgnoresSkywalkVoice() async throws {
        let connection = RemoteConnectionClient.reviewDemo(runtime: RemoteReviewDemoRuntime())
        try await connection.sendSkywalkVoice(.init(utteranceID: UUID(), content: .begin))
    }

    @Test func reviewDemoReportsTrackpadGranted() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let eventTask = Task { () -> RemoteConnectionEvent? in
            var events = connection.events().makeAsyncIterator()
            return await events.next()
        }
        await Task.yield()

        try await connection.sendTrackpad([.move(dx: 1, dy: 1)])
        try await connection.requestTrackpadStatus(true)
        #expect(await eventTask.value == .trackpad(RemoteReviewDemoRuntime.studioMacID, .init(accessibilityGranted: true)))
    }

    @Test func runtimeTrackpadCommandsFailWhenOffline() async {
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        await #expect(throws: RemoteProtocolError.self) { try await runtime.requestTrackpadStatus(prompt: false) }
        await #expect(throws: RemoteProtocolError.self) { try await runtime.sendTrackpad([.move(dx: 1, dy: 0)]) }
    }

    @Test(.timeLimit(.minutes(1)))
    func runtimeMapsBrightnessSnapshotsToConnectionEvents() async throws {
        let macID = UUID()
        let brightness = RemoteBrightnessSnapshot(revision: 2, displays: [
            .init(id: 7, name: "Studio Display", control: .ddc, level: 0.5, hasError: false),
        ])
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 72, count: 32),
            stayConnected: true,
            brightnessSnapshotOnSubscribe: brightness
        )
        defer { server.cancel() }
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        let eventTask = Task { () -> RemoteConnectionEvent? in
            for await event in runtime.makeConnectionEventStream() {
                if case .brightness = event { return event }
            }
            return nil
        }
        defer { eventTask.cancel() }
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )

        try await runtime.setBrightnessStreaming(true)

        #expect(await eventTask.value == .brightness(macID, brightness))
        #expect(await server.receivedMessages.contains(.brightnessSubscriptionUpdate(true)))
        await runtime.setForegrounded(false)
    }

    @Test(.timeLimit(.minutes(1)))
    func runtimeMapsMenuBarSpacingSnapshotsToConnectionEvents() async throws {
        let macID = UUID()
        let spacing = RemoteMenuBarSpacingSnapshot.fixture(revision: 2, spacing: 8)
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 76, count: 32),
            stayConnected: true,
            menuBarSpacingSnapshotOnSubscribe: spacing
        )
        defer { server.cancel() }
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        let eventTask = Task { () -> RemoteConnectionEvent? in
            for await event in runtime.makeConnectionEventStream() {
                if case .menuBarSpacing = event { return event }
            }
            return nil
        }
        defer { eventTask.cancel() }
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )

        try await runtime.setMenuBarSpacingStreaming(true)

        #expect(await eventTask.value == .menuBarSpacing(macID, spacing))
        #expect(await server.receivedMessages.contains(.menuBarSpacingSubscriptionUpdate(true)))
        await runtime.setForegrounded(false)
    }

    @Test(.timeLimit(.minutes(1)))
    func runtimeMapsHomeAssistantMessagesToConnectionEvents() async throws {
        let macID = UUID()
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 77, count: 32),
            stayConnected: true,
            homeAssistantEntitiesOnSubscribe: RemoteHomeAssistantEntity.home
        )
        defer { server.cancel() }
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        let eventTask = Task { () -> [RemoteConnectionEvent] in
            var received: [RemoteConnectionEvent] = []
            for await event in runtime.makeConnectionEventStream() {
                switch event {
                case .homeAssistant, .homeAssistantResult: received.append(event)
                default: break
                }
                if received.count == 2 { break }
            }
            return received
        }
        defer { eventTask.cancel() }
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        let subscription = RemoteHomeAssistantSubscription(id: UUID(), scope: .all)
        let command = RemoteHomeAssistantCommand(requestID: UUID(), entityID: "switch.coffee", action: .turnOn)

        try await runtime.setHomeAssistantSubscription(subscription)
        try await runtime.sendHomeAssistant(command)

        #expect(await eventTask.value == [
            .homeAssistant(macID, .init(subscriptionID: subscription.id, status: .connected, entities: RemoteHomeAssistantEntity.home)),
            .homeAssistantResult(macID, .init(requestID: command.requestID, failure: .rejected)),
        ])
        await runtime.setForegrounded(false)
    }

    @Test func homeAssistantNeedsAConnectedMac() async {
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        let operations: [@Sendable () async throws -> Void] = [
            { try await runtime.setHomeAssistantSubscription(.init(id: UUID(), scope: .all)) },
            { try await runtime.sendHomeAssistant(.init(requestID: UUID(), entityID: "light.a", action: .turnOn)) },
        ]
        for operation in operations {
            let error = await #expect(throws: RemoteProtocolError.self) { try await operation() }
            #expect(error?.message == "Mac is offline")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func reviewDemoChangesMenuBarSpacingAndAppliesIt() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)
        var events = connection.events().makeAsyncIterator()

        func nextSnapshot(
            where matches: (RemoteMenuBarSpacingSnapshot) -> Bool
        ) async throws -> RemoteMenuBarSpacingSnapshot {
            while let event = await events.next() {
                guard case let .menuBarSpacing(macID, snapshot) = event, matches(snapshot) else { continue }
                #expect(macID == RemoteReviewDemoRuntime.studioMacID)
                return snapshot
            }
            throw TestProtocolError.unexpectedMessage
        }

        try await connection.setMenuBarSpacingStreaming(true)
        let initial = try await nextSnapshot { _ in true }
        #expect(initial.spacing == 16)
        #expect(initial.appsStatus == .complete)
        #expect(initial.apps.count == 4)
        #expect(initial.apps.filter(\.needsCare).count == 1)
        #expect(initial.apps.filter(\.hasDockIcon).count == 1)
        #expect(initial.isApplying == false)

        try await connection.sendMenuBarSpacing(.setSpacing(8))
        let changing = try await nextSnapshot { $0.spacing == 8 }
        #expect(changing.isUpdatingApps)
        let changed = try await nextSnapshot { $0.isUpdatingApps == false }
        #expect(changed.revision > initial.revision)

        try await connection.sendMenuBarSpacing(.apply(appIDs: changed.apps.map(\.id)))
        let applied = try await nextSnapshot { $0.isApplying == false && $0.apps.allSatisfy { $0.isPending == false } }
        #expect(applied.spacing == 8)
        #expect(applied.apps.count == 4)
        #expect(applied.problems.isEmpty)
    }

    @Test func reviewDemoStreamsAndUpdatesBrightness() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let eventTask = Task { () -> [RemoteConnectionEvent?] in
            var events = connection.events().makeAsyncIterator()
            return [await events.next(), await events.next()]
        }
        await Task.yield()

        try await connection.setBrightnessStreaming(true)
        try await connection.sendBrightness(.setLevel(displayID: 2, level: 0.25))
        let received = await eventTask.value

        guard case let .brightness(macID, initial)? = received.first,
              case let .brightness(_, updated)? = received.last else {
            Issue.record("Demo Brightness streaming must publish snapshots.")
            return
        }
        #expect(macID == RemoteReviewDemoRuntime.studioMacID)
        #expect(initial.displays.map(\.control) == [.native, .ddc])
        #expect(initial.displays.map(\.level) == [0.7, 0.5])
        #expect(updated.revision > initial.revision)
        #expect(updated.displays.first { $0.id == 2 }?.level == 0.25)
    }

    @Test(.timeLimit(.minutes(1)))
    func reviewDemoStreamsScreenshotsAndDeletes() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let client = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let macID = RemoteReviewDemoRuntime.studioMacID
        var events = client.events().makeAsyncIterator()

        try await client.setScreenshotsStreaming(true)
        var library: RemoteScreenshotLibrary?
        var streamedMacID: UUID?
        while library == nil, let event = await events.next() {
            if case let .screenshots(id, value) = event { (streamedMacID, library) = (id, value) }
        }
        let initial = try #require(library)
        let items = initial.items
        #expect(streamedMacID == macID)
        #expect(items.count == 4)
        #expect(items.contains { $0.isPinned })
        #expect(items.allSatisfy { $0.contentType == "public.png" && $0.fileName.hasSuffix(".png") })

        let thumbs = try await client.fetchScreenshotThumbnails(.init(
            macID: macID,
            request: .init(requestID: UUID(), ids: items.map(\.id))
        ))
        #expect(thumbs.thumbnails.count == 4)
        #expect(thumbs.missingIDs.isEmpty)
        for thumbnail in thumbs.thumbnails {
            let image = try #require(UIImage(data: thumbnail.jpegData))
            #expect(max(image.size.width, image.size.height) * image.scale <= CGFloat(RemoteScreenshotLimits.maximumThumbnailPixel))
            #expect(thumbnail.jpegData.starts(with: [0xFF, 0xD8]))
        }

        let image = try await client.fetchScreenshotImage(.init(
            macID: macID,
            request: .init(requestID: UUID(), itemID: items[0].id, revision: items[0].revision)
        ))
        #expect(image.contentType == "public.png")
        let imageData = try Data(contentsOf: image.fileURL)
        #expect(imageData.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(UIImage(data: imageData) != nil)

        let deleted = try await client.deleteScreenshots(.init(
            macID: macID,
            request: .init(requestID: UUID(), ids: [items[0].id])
        ))
        #expect(deleted.failedIDs.isEmpty)
        var updated: RemoteScreenshotLibrary?
        while updated == nil, let event = await events.next() {
            if case let .screenshots(_, value) = event, value.revision > initial.revision { updated = value }
        }
        #expect(updated?.items.map(\.id) == Array(items.dropFirst()).map(\.id))
    }

    @Test(.timeLimit(.minutes(1)))
    func reviewDemoScreenshotRequestsRejectOtherMacsAndUnknownRevisions() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let client = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let item = try #require(RemoteReviewDemoRuntime.makeScreenshotLibrary().items.first)

        await #expect(throws: RemoteProtocolError.self) {
            try await client.fetchScreenshotThumbnails(.init(
                macID: RemoteReviewDemoRuntime.travelMacID,
                request: .init(requestID: UUID(), ids: [item.id])
            ))
        }
        await #expect(throws: RemoteProtocolError.self) {
            try await client.fetchScreenshotImage(.init(
                macID: RemoteReviewDemoRuntime.studioMacID,
                request: .init(requestID: UUID(), itemID: item.id, revision: item.revision + 1)
            ))
        }
        let missing = try await client.fetchScreenshotThumbnails(.init(
            macID: RemoteReviewDemoRuntime.studioMacID,
            request: .init(requestID: UUID(), ids: [UUID()])
        ))
        #expect(missing.thumbnails.isEmpty)
        #expect(missing.missingIDs.count == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func reviewDemoResetRestoresTheScreenshotLibrary() async throws {
        let runtime = RemoteReviewDemoRuntime()
        let client = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let canonical = RemoteReviewDemoRuntime.makeScreenshotLibrary()
        _ = try await client.deleteScreenshots(.init(
            macID: RemoteReviewDemoRuntime.studioMacID,
            request: .init(requestID: UUID(), ids: canonical.items.map(\.id))
        ))
        await runtime.reset()

        var events = client.events().makeAsyncIterator()
        try await client.setScreenshotsStreaming(true)
        var library: RemoteScreenshotLibrary?
        while library == nil, let event = await events.next() {
            if case let .screenshots(_, value) = event { library = value }
        }
        #expect(library == canonical)
    }

    @Test(.timeLimit(.minutes(1)))
    func reviewDemoImageClientCachesOriginalsOnlyInTheDemoCache() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReviewDemoScreenshots-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let runtime = RemoteReviewDemoRuntime()
        let connection = RemoteConnectionClient.reviewDemo(runtime: runtime)
        let cache = RemoteScreenshotCacheClient.live(root: root)
        let images = RemoteScreenshotImageClient.reviewDemo(connection: connection, cache: cache)
        let macID = RemoteReviewDemoRuntime.studioMacID
        let library = RemoteReviewDemoRuntime.makeScreenshotLibrary()
        let item = try #require(library.items.first)
        _ = await cache.replaceLibrary(macID, library)

        let url = try await images.load(macID, item)

        #expect(url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/"))
        #expect(url.lastPathComponent == item.fileName)
        #expect(UIImage(data: try Data(contentsOf: url)) != nil)
        #expect(await cache.imageURL(macID, item) == url)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [UInt16(8), 9])
    func screenshotMessagesRequireProtocolNine(minor: UInt16) async throws {
        let macID = UUID()
        let credential = Data(repeating: 21, count: 32)
        let item = RemoteScreenshotItem(
            id: UUID(),
            fileName: "a.png",
            contentType: "public.png",
            createdAt: .init(timeIntervalSince1970: 1),
            isPinned: false,
            revision: 0,
            byteCount: 3
        )
        let library = RemoteScreenshotLibrary(revision: 2, isCollectionEnabled: true, items: [item])
        let thumbnail = try RemoteScreenshotThumbnail(itemID: item.id, revision: 0, jpegData: Data([1]))
        let original = Data(repeating: 3, count: RemoteScreenshotLimits.maximumChunkBytes + 1)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            if minor >= 9 {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .screenshotsSubscriptionUpdate(true))
                try await io.send(.encrypted(try crypto.seal(.screenshotsLibrary(library))))
                guard case let .screenshotThumbnailsRequest(thumbs) = try await receiveEncrypted(io: io, crypto: crypto) else {
                    throw TestProtocolError.unexpectedMessage
                }
                try await io.send(.encrypted(try crypto.seal(.screenshotThumbnailsResult(.init(
                    requestID: thumbs.requestID,
                    thumbnails: [thumbnail],
                    missingIDs: []
                )))))
                guard case let .screenshotImageRequest(image) = try await receiveEncrypted(io: io, crypto: crypto) else {
                    throw TestProtocolError.unexpectedMessage
                }
                for message in try RemoteScreenshotImageEncoder.messages(request: image, contentType: "public.png", data: original) {
                    try await io.send(.encrypted(try crypto.seal(message)))
                }
                guard case let .screenshotDeleteRequest(delete) = try await receiveEncrypted(io: io, crypto: crypto) else {
                    throw TestProtocolError.unexpectedMessage
                }
                try await io.send(.encrypted(try crypto.seal(.screenshotDeleteResult(.init(
                    requestID: delete.requestID,
                    failedIDs: [item.id]
                )))))
                _ = try? await io.receive()
            } else {
                #expect(try await receiveEncrypted(io: io, crypto: crypto) == .catalogRequest)
            }
            await io.cancel()
        }
        let (events, eventContinuation) = AsyncStream.makeStream(of: RemoteMessage.self)
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { eventContinuation.yield($0) }
        )
        session.startReceiving()
        if minor >= 9 {
            try await session.setScreenshotsStreaming(true)
            var eventIterator = events.makeAsyncIterator()
            #expect(await eventIterator.next() == .screenshotsLibrary(library))
            let thumbs = try await session.fetchScreenshotThumbnails(.init(requestID: UUID(), ids: [item.id]))
            #expect(thumbs.thumbnails == [thumbnail])
            let payload = try await session.fetchScreenshotImage(.init(requestID: UUID(), itemID: item.id, revision: 0))
            #expect(payload.contentType == "public.png")
            #expect(try Data(contentsOf: payload.fileURL) == original)
            let deleted = try await session.deleteScreenshots(.init(requestID: UUID(), ids: [item.id]))
            #expect(deleted.failedIDs == [item.id])
            await session.close()
        } else {
            for operation in [
                { try await session.setScreenshotsStreaming(true) },
                { _ = try await session.fetchScreenshotThumbnails(.init(requestID: UUID(), ids: [item.id])) },
                { _ = try await session.fetchScreenshotImage(.init(requestID: UUID(), itemID: item.id, revision: 0)) },
                { _ = try await session.deleteScreenshots(.init(requestID: UUID(), ids: [item.id])) },
            ] as [@Sendable () async throws -> Void] {
                do {
                    try await operation()
                    Issue.record("Screenshot messages must not be sent to a 1.8 Mac.")
                } catch let error as RemoteProtocolError {
                    #expect(error.code == .upgradeRequired)
                }
            }
            try await session.requestCatalog()
        }
        eventContinuation.finish()
        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func screenshotImageWithTamperedChunkFailsTheRequestOnly() async throws {
        let itemID = UUID()
        let thumbnail = try RemoteScreenshotThumbnail(itemID: itemID, revision: 0, jpegData: Data([1]))
        try await withScreenshotLoopback(server: { io, crypto in
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .screenshotsSubscriptionUpdate(true))
            guard case let .screenshotImageRequest(image) = try await receiveEncrypted(io: io, crypto: crypto),
                  case let .screenshotImageManifest(manifest)? = try RemoteScreenshotImageEncoder.messages(
                      request: image,
                      contentType: "public.png",
                      data: Data(repeating: 7, count: 16)
                  ).first else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.screenshotImageManifest(manifest))))
            let tampered = try RemoteScreenshotImageChunk(
                requestID: manifest.requestID,
                index: 0,
                data: Data(repeating: 0, count: manifest.byteCount)
            )
            try await io.send(.encrypted(try crypto.seal(.screenshotImageChunk(tampered))))
            guard case let .screenshotThumbnailsRequest(thumbs) = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.screenshotThumbnailsResult(.init(
                requestID: thumbs.requestID,
                thumbnails: [thumbnail],
                missingIDs: []
            )))))
        }, client: { session, _ in
            try await session.setScreenshotsStreaming(true)
            let error = await #expect(throws: RemoteProtocolError.self) {
                _ = try await session.fetchScreenshotImage(.init(requestID: UUID(), itemID: itemID, revision: 0))
            }
            #expect(error?.code == .invalidFrame)
            // The session stays open: a following request still succeeds.
            let thumbs = try await session.fetchScreenshotThumbnails(.init(requestID: UUID(), ids: [itemID]))
            #expect(thumbs.thumbnails == [thumbnail])
        })
    }

    @Test(.timeLimit(.minutes(1)))
    func screenshotRequestFailedResolvesTheMatchingRequest() async throws {
        let failure = RemoteProtocolError(code: .controlNotFound, message: "The screenshot no longer exists")
        try await withScreenshotLoopback(server: { io, crypto in
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .screenshotsSubscriptionUpdate(true))
            guard case let .screenshotImageRequest(image) = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.screenshotRequestFailed(.init(
                requestID: image.requestID,
                error: failure
            )))))
        }, client: { session, _ in
            try await session.setScreenshotsStreaming(true)
            let error = await #expect(throws: RemoteProtocolError.self) {
                _ = try await session.fetchScreenshotImage(.init(requestID: UUID(), itemID: UUID(), revision: 0))
            }
            #expect(error == failure)
        })
    }

    @Test(.timeLimit(.minutes(1)))
    func newerScreenshotImageRequestSupersedesThePendingOne() async throws {
        let itemID = UUID()
        let original = Data(repeating: 5, count: 32)
        let (requests, requestReceived) = AsyncStream.makeStream(of: Void.self)
        try await withScreenshotLoopback(server: { io, crypto in
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .screenshotsSubscriptionUpdate(true))
            guard case .screenshotImageRequest = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            requestReceived.yield()
            guard case let .screenshotImageRequest(newer) = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            // Like the Mac host, the superseded transfer ends silently.
            for message in try RemoteScreenshotImageEncoder.messages(request: newer, contentType: "public.jpeg", data: original) {
                try await io.send(.encrypted(try crypto.seal(message)))
            }
        }, client: { session, _ in
            try await session.setScreenshotsStreaming(true)
            let superseded = Task {
                try await session.fetchScreenshotImage(.init(requestID: UUID(), itemID: itemID, revision: 0))
            }
            var iterator = requests.makeAsyncIterator()
            await iterator.next()
            let payload = try await session.fetchScreenshotImage(.init(requestID: UUID(), itemID: itemID, revision: 1))
            #expect(payload.contentType == "public.jpeg")
            #expect(try Data(contentsOf: payload.fileURL) == original)
            await #expect(throws: CancellationError.self) { _ = try await superseded.value }
        })
    }

    @Test(.timeLimit(.minutes(1)))
    func disablingScreenshotStreamingFailsPendingRequests() async throws {
        let (requests, requestReceived) = AsyncStream.makeStream(of: Void.self)
        try await withScreenshotLoopback(server: { io, crypto in
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .screenshotsSubscriptionUpdate(true))
            guard case .screenshotImageRequest = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            requestReceived.yield()
            guard case .screenshotThumbnailsRequest = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            requestReceived.yield()
            // The Mac cancels pending work on unsubscribe and never replies.
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .screenshotsSubscriptionUpdate(false))
        }, client: { session, _ in
            try await session.setScreenshotsStreaming(true)
            var iterator = requests.makeAsyncIterator()
            let image = Task {
                try await session.fetchScreenshotImage(.init(requestID: UUID(), itemID: UUID(), revision: 0))
            }
            await iterator.next()
            let thumbnails = Task {
                try await session.fetchScreenshotThumbnails(.init(requestID: UUID(), ids: [UUID()]))
            }
            await iterator.next()
            try await session.setScreenshotsStreaming(false)
            await #expect(throws: CancellationError.self) { _ = try await image.value }
            await #expect(throws: CancellationError.self) { _ = try await thumbnails.value }
        })
    }

    @Test(.timeLimit(.minutes(1)))
    func closingTheSessionFailsPendingScreenshotRequests() async throws {
        let (requests, requestReceived) = AsyncStream.makeStream(of: Void.self)
        try await withScreenshotLoopback(server: { io, crypto in
            #expect(try await receiveEncrypted(io: io, crypto: crypto) == .screenshotsSubscriptionUpdate(true))
            guard case .screenshotDeleteRequest = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            requestReceived.yield()
        }, client: { session, _ in
            try await session.setScreenshotsStreaming(true)
            let delete = Task {
                try await session.deleteScreenshots(.init(requestID: UUID(), ids: [UUID()]))
            }
            var iterator = requests.makeAsyncIterator()
            await iterator.next()
            await session.close()
            await #expect(throws: CancellationError.self) { _ = try await delete.value }
        })
    }

    @Test(.timeLimit(.minutes(1)))
    func runtimeMapsScreenshotLibrariesToConnectionEvents() async throws {
        let macID = UUID()
        let library = RemoteScreenshotLibrary(revision: 3, isCollectionEnabled: false, items: [
            .init(
                id: UUID(),
                fileName: "Screenshot.png",
                contentType: "public.png",
                createdAt: .init(timeIntervalSince1970: 10),
                isPinned: true,
                revision: 1,
                byteCount: 42
            ),
        ])
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 73, count: 32),
            stayConnected: true,
            screenshotsLibraryOnSubscribe: library
        )
        defer { server.cancel() }
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        let eventTask = Task { () -> RemoteConnectionEvent? in
            for await event in runtime.makeConnectionEventStream() {
                if case .screenshots = event { return event }
            }
            return nil
        }
        defer { eventTask.cancel() }
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )

        try await runtime.setScreenshotsStreaming(true)

        #expect(await eventTask.value == .screenshots(macID, library))
        #expect(await server.receivedMessages.contains(.screenshotsSubscriptionUpdate(true)))
        await runtime.setForegrounded(false)
    }

    // MARK: Background hold for original transfers

    @Test(.timeLimit(.minutes(1)))
    func backgroundingDefersSessionCloseUntilTheOriginalTransferFinishes() async throws {
        let transfer = try await makeHeldTransfer()
        defer { transfer.server.cancel() }

        await transfer.runtime.setForegrounded(false)

        #expect(await transfer.runtime.snapshot().authenticatedSessionID == transfer.sessionID)
        let lifecycle = await transfer.runtime.lifecycleSnapshot
        #expect(lifecycle.foregrounded == false)
        #expect(lifecycle.ownsBrowser == false)
        #expect(lifecycle.hasConnectionTask == false)
        #expect(transfer.backgroundTasks.values == .init(began: 1, ended: 0))
        #expect(transfer.closes.count == 0)

        await transfer.gate.open()
        #expect(try Data(contentsOf: await transfer.fetch.value.fileURL) == transfer.original)
        #expect(await waitUntil { await transfer.runtime.snapshot().authenticatedSessionID == nil })
        #expect(await waitUntil { transfer.backgroundTasks.values == .init(began: 1, ended: 1) })
        #expect(transfer.closes.count == 1)
        #expect((await transfer.runtime.lifecycleSnapshot).foregrounded == false)
    }

    @Test(.timeLimit(.minutes(1)))
    func backgroundHoldLastsUntilTheTransferOperationReturns() async throws {
        let saveGate = OperationGate()
        let transfer = try await makeHeldTransfer(saveGate: saveGate)
        defer { transfer.server.cancel() }

        await transfer.runtime.setForegrounded(false)
        await transfer.gate.open()
        // The original arrived but is still being written to the cache.
        await saveGate.waitUntilEntered()
        try await Task.sleep(for: .milliseconds(100))
        #expect(await transfer.runtime.snapshot().authenticatedSessionID == transfer.sessionID)
        #expect(transfer.backgroundTasks.values == .init(began: 1, ended: 0))

        await saveGate.open()
        #expect(try Data(contentsOf: await transfer.fetch.value.fileURL) == transfer.original)
        #expect(await waitUntil { transfer.backgroundTasks.values == .init(began: 1, ended: 1) })
        #expect(await transfer.runtime.snapshot().authenticatedSessionID == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func backgroundHoldClosesTheSessionWhenTheGracePeriodExpires() async throws {
        let transfer = try await makeHeldTransfer(gracePeriod: .milliseconds(200))
        defer { transfer.server.cancel() }

        await transfer.runtime.setForegrounded(false)
        #expect(await transfer.runtime.snapshot().authenticatedSessionID == transfer.sessionID)

        await #expect(throws: CancellationError.self) { try await transfer.fetch.value }
        #expect(await waitUntil { await transfer.runtime.snapshot().authenticatedSessionID == nil })
        #expect(await waitUntil { transfer.backgroundTasks.values == .init(began: 1, ended: 1) })
        #expect(transfer.closes.count == 1)
        await transfer.gate.open()
    }

    @Test(.timeLimit(.minutes(1)))
    func foregroundingDuringTheBackgroundHoldKeepsTheSameSession() async throws {
        let transfer = try await makeHeldTransfer(gracePeriod: .milliseconds(300))
        defer { transfer.server.cancel() }

        await transfer.runtime.setForegrounded(false)
        await transfer.runtime.setForegrounded(true)

        #expect(transfer.backgroundTasks.values == .init(began: 1, ended: 1))
        #expect(await transfer.runtime.snapshot().authenticatedSessionID == transfer.sessionID)
        #expect((await transfer.runtime.lifecycleSnapshot).hasConnectionTask == false)
        await transfer.gate.open()
        #expect(try Data(contentsOf: await transfer.fetch.value.fileURL) == transfer.original)
        // Neither the finished transfer nor the cancelled grace period closes a foreground session.
        try await Task.sleep(for: .milliseconds(500))
        #expect(await transfer.runtime.snapshot().authenticatedSessionID == transfer.sessionID)
        #expect(transfer.closes.count == 0)

        await transfer.runtime.setForegrounded(false)
        #expect(await transfer.runtime.snapshot().authenticatedSessionID == nil)
        #expect(transfer.closes.count == 1)
        #expect(transfer.backgroundTasks.values == .init(began: 1, ended: 1))
    }

    @Test(.timeLimit(.minutes(1)))
    func backgroundTaskExpirationEndsTheHold() async throws {
        let transfer = try await makeHeldTransfer()
        defer { transfer.server.cancel() }

        await transfer.runtime.setForegrounded(false)
        transfer.backgroundTasks.expireAll()

        await #expect(throws: CancellationError.self) { try await transfer.fetch.value }
        #expect(await waitUntil { await transfer.runtime.snapshot().authenticatedSessionID == nil })
        #expect(transfer.closes.count == 1)
        await transfer.gate.open()
    }

    @Test(.timeLimit(.minutes(1)))
    func forgettingTheMacDuringTheBackgroundHoldEndsIt() async throws {
        let transfer = try await makeHeldTransfer()
        defer { transfer.server.cancel() }

        await transfer.runtime.setForegrounded(false)
        try await transfer.runtime.forgetMac(transfer.macID)

        #expect(await transfer.runtime.snapshot().authenticatedSessionID == nil)
        await #expect(throws: (any Error).self) { try await transfer.fetch.value }
        #expect(await waitUntil { transfer.backgroundTasks.values == .init(began: 1, ended: 1) })
        #expect(transfer.closes.count == 1)
        await transfer.gate.open()
    }

    @Test(.timeLimit(.minutes(1)))
    func backgroundingWithoutAnOriginalTransferClosesTheSessionImmediately() async throws {
        let macID = UUID()
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 74, count: 32),
            stayConnected: true
        )
        defer { server.cancel() }
        let backgroundTasks = BackgroundTaskRecorder()
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID(),
            backgroundTasks: backgroundTasks.client
        )
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        #expect(await runtime.snapshot().authenticatedSessionID != nil)

        await runtime.setForegrounded(false)

        #expect(await runtime.snapshot().authenticatedSessionID == nil)
        #expect(backgroundTasks.values == .init(began: 0, ended: 0))
    }

    @Test func runtimeRejectsScreenshotRequestsForAnUnselectedMac() async throws {
        let runtime = RemoteConnectionRuntime(persistence: .inMemory(), keychain: .inMemory(), deviceID: UUID())
        let macID = UUID()
        for operation in [
            { _ = try await runtime.fetchScreenshotThumbnails(.init(macID: macID, request: .init(requestID: UUID(), ids: []))) },
            { _ = try await runtime.fetchScreenshotImage(.init(macID: macID, request: .init(requestID: UUID(), itemID: UUID(), revision: 0))) },
            { _ = try await runtime.deleteScreenshots(.init(macID: macID, request: .init(requestID: UUID(), ids: []))) },
        ] as [@Sendable () async throws -> Void] {
            let error = await #expect(throws: RemoteProtocolError.self) { try await operation() }
            #expect(error?.code == .authenticationFailed)
        }
        let error = await #expect(throws: RemoteProtocolError.self) { try await runtime.setScreenshotsStreaming(true) }
        #expect(error?.code == .authenticationFailed)
    }

    @Test(.timeLimit(.minutes(1)))
    func existingCredentialAuthenticatesWithoutPairing() async throws {
        let macID = UUID()
        let deviceID = UUID()
        let credential = Data(repeating: 17, count: 32)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            let first = try await io.receive()
            guard case let .clientHello(hello)? = first.plaintext else { throw TestProtocolError.unexpectedMessage }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .current,
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 7, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(
                key: key,
                hello: hello,
                credential: credential,
                transcript: transcript
            )
            let authentication = try await receiveEncrypted(io: io, crypto: crypto)
            guard case let .authenticationProof(proof) = authentication else { throw TestProtocolError.unexpectedMessage }
            #expect(proof.deviceID == deviceID)
            #expect(RemoteHandshakeCrypto.verifyAuthenticationProof(
                proof.proof,
                credential: credential,
                transcript: transcript
            ))
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 3
            ))))))
            await io.cancel()
        }

        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: deviceID,
            deviceName: "Test iPad",
            event: { _ in }
        )

        try await server.value
        await session.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [OfflineRevocationProofMode.valid, .replayedTranscript, .invalid])
    func offlineRevocationRequiresFreshValidProof(mode: OfflineRevocationProofMode) async throws {
        let macID = UUID()
        let deviceID = UUID()
        let credential = Data(repeating: 23, count: 32)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, continuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { continuation.yield($0) }
        try await start(listener)
        defer {
            continuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .current,
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 5, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            _ = try await io.receive()
            let transcript: Data
            switch mode {
            case .valid, .invalid:
                transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            case .replayedTranscript:
                transcript = try RemoteHandshakeCrypto.transcript(
                    client: hello,
                    server: .init(
                        version: .current,
                        macID: macID,
                        macName: "Studio",
                        ephemeralPublicKey: key.publicKey.rawRepresentation,
                        challenge: Data(repeating: 6, count: 32)
                    )
                )
            }
            let verifier = RemoteHandshakeCrypto.revocationVerifier(credential: credential)
            let proof = mode == .invalid
                ? Data(repeating: 0, count: 32)
                : RemoteHandshakeCrypto.revocationProof(verifier: verifier, transcript: transcript)
            try await io.send(.plaintext(.credentialRevocationProof(.init(
                deviceID: deviceID,
                proof: proof
            ))))
            await io.cancel()
        }

        do {
            _ = try await RemoteClientSession.authenticate(
                endpoint: .hostPort(host: .ipv4(.loopback), port: port),
                expectedMacID: macID,
                credential: credential,
                deviceID: deviceID,
                deviceName: "Test iPhone",
                event: { _ in }
            )
            Issue.record("Expected authentication to reject the revoked credential")
        } catch is RemoteClientSession.AuthenticatedCredentialRevocation {
            #expect(mode == .valid)
        } catch let error as RemoteProtocolError {
            #expect(mode != .valid)
            #expect(error.code == .authenticationFailed)
        }
        try await server.value
    }

    @Test(.timeLimit(.minutes(1)))
    func manualPairingAgainReturnsPersistedFallbackThroughFinalization() async throws {
        let macID = UUID()
        let server = try await PairingLoopbackServer.start(
            macID: macID, code: "ABCDEFGH2345", credential: Data(repeating: 31, count: 32)
        )
        defer { server.cancel() }
        var previous = PairedMac(id: macID, displayName: "Studio", requiresPairing: true)
        previous.tailscaleEndpoint = try RemoteDirectEndpoint(host: "studio.example.ts.net", port: 47831)
        let persistence = RemotePersistenceClient.inMemory()
        try await persistence.savePairedMacs([previous])
        let runtime = RemoteConnectionRuntime(persistence: persistence, keychain: .inMemory(), deviceID: UUID())
        let prepared = try await runtime.preparePairing(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345", deviceName: "Test iPhone"
        )
        #expect(prepared.mac.tailscaleEndpoint == previous.tailscaleEndpoint)
        let finalized = try await runtime.finalizePairing(prepared.transactionID)
        #expect(finalized.tailscaleEndpoint == previous.tailscaleEndpoint)
        #expect(try await persistence.loadPairedMacs() == [finalized])
    }

    @Test(.timeLimit(.minutes(1)))
    func metadataFailureAfterRemoteAuthenticationRollsBackCandidateCredential() async throws {
        let macID = UUID()
        let credential = Data(repeating: 31, count: 32)
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: credential
        )
        defer { server.cancel() }
        var persistence = RemotePersistenceClient.inMemory()
        persistence.preparePairingState = { _, _, _ in throw ConnectionStorageError.metadata }
        let keychain = RemoteKeychainClient.inMemory()
        let runtime = RemoteConnectionRuntime(persistence: persistence, keychain: keychain, deviceID: UUID())
        let discovered = DiscoveredMac(
            id: macID,
            displayName: "Studio",
            endpoint: server.endpoint,
            protocolVersion: .current
        )

        await #expect(throws: ConnectionStorageError.metadata) {
            try await runtime.prepareAndFinalizeForTest(discovered, code: "ABCDEFGH2345", deviceName: "Test iPhone")
        }

        #expect(try await keychain.loadCredential(macID) == nil)
        await server.waitUntilFinished()
    }

    @Test(.timeLimit(.minutes(1)))
    func forgettingAuthenticatedMacClosesSessionBeforeDeletingCredential() async throws {
        let macID = UUID()
        let credential = Data(repeating: 33, count: 32)
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: credential,
            stayConnected: true
        )
        defer { server.cancel() }
        let operations = ForgetOperationRecorder()
        let credentials = OrderedCredentialStore(recorder: operations)
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: credentials.client,
            deviceID: UUID(),
            closeSession: { session in
                await operations.record(.close)
                await session.close()
            }
        )
        let discovered = DiscoveredMac(
            id: macID,
            displayName: "Studio",
            endpoint: server.endpoint,
            protocolVersion: .current
        )
        _ = try await runtime.prepareAndFinalizeForTest(discovered, code: "ABCDEFGH2345", deviceName: "Test iPhone")

        try await runtime.forgetMac(macID)

        #expect(await operations.values.suffix(2) == [.close, .deleteCredential])
        #expect(try await credentials.client.loadCredential(macID) == nil)
        await server.waitUntilFinished()
    }

    @Test func forgettingMacRemovesItsScreenshotCache() async throws {
        let removed = ScreenshotCacheRemovalRecorder()
        var cache = RemoteScreenshotCacheClient.noop
        cache.removeMac = { await removed.record($0) }
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID(),
            screenshotCache: cache
        )

        try await runtime.forgetMac(firstMac)

        #expect(await removed.values == [firstMac])
    }

    @Test(.timeLimit(.minutes(1)))
    @MainActor
    func rootPairAdoptsInstalledRuntimeSessionWithoutSelectingOrReconnecting() async throws {
        let macID = UUID()
        let credential = Data(repeating: 35, count: 32)
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: credential,
            awaitOneMessageAfterCommit: true
        )
        defer { server.cancel() }
        let closes = SessionCloseRecorder()
        let selections = RuntimeSelectionRecorder()
        let persistence = RemotePersistenceClient.inMemory()
        let runtime = RemoteConnectionRuntime(
            persistence: persistence,
            keychain: .inMemory(),
            deviceID: UUID(),
            catalogRequest: { _ in },
            closeSession: { session in
                await closes.record()
                await session.close()
            }
        )
        let paired = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        var connection = RemoteConnectionClient.testValue
        connection.adoptPairedMac = { await runtime.adoptPairedMac($0) }
        connection.select = { mac in
            await selections.record(mac?.id)
            await runtime.select(mac)
        }
        let store = TestStore(initialState: RemoteAppFeature.State(hasCompletedInitialSetup: false)) {
            RemoteAppFeature()
        } withDependencies: {
            $0.remoteConnection = connection
            $0.remotePersistence.saveAppState = { _ in }
            $0.remotePersistence.loadSystemMonitorLayout = { _ in nil }
            $0.remotePersistence.loadAphroditeLibrary = { _ in nil }
        }
        let intent = RemoteAppPersistenceIntent(
            writerID: store.state.persistenceWriterID,
            sequence: 1,
            selectedMacID: macID,
            hasCompletedInitialSetup: true
        )

        await store.send(.requiredGlobalSettings(.delegate(.paired(paired)))) {
            $0.requiredGlobalSettings = nil
            $0.pairedMacs = [paired]
            $0.selectedMacID = macID
            $0.metadataRefreshGeneration = 1
            $0.pairAdoptionGeneration = 1
            $0.hasCompletedInitialSetup = true
            $0.nextPersistenceSequence = 1
            $0.pendingPersistenceIntent = intent
            $0.isPersisting = true
            $0.syncSelectedMacChildren(macID, .offline(nil))
            $0.systemMonitorLayoutGeneration = 1
        }
        // The selection's per-Mac context for the usage, Aphrodite and Screenshots children.
        await store.receive(.codexUsage(.contextChanged(macID: macID, sessionID: nil))) {
            $0.codexUsage.selectedMacID = macID
        }
        await store.receive(.claudeUsage(.contextChanged(macID: macID, sessionID: nil))) {
            $0.claudeUsage.selectedMacID = macID
        }
        await store.receive(.aphrodite(.selectedMacChanged(macID))) {
            $0.aphrodite.selectedMacID = macID
            $0.aphrodite.isLoading = true
        }
        await store.receive(.screenshots(.contextChanged(macID: macID, connectionState: .offline(nil)))) {
            $0.screenshots.selectedMacID = macID
            $0.screenshots.connectionState = .offline(nil)
            $0.screenshots.cacheGeneration += 1
        }
        await store.receive(.persistenceResponse(intent, .success)) {
            $0.pendingPersistenceIntent = nil
            $0.isPersisting = false
        }
        await store.receive(.systemMonitorLayoutLoaded(1, macID, .success(nil)))
        await store.receive(.pairAdoptionResponse(1, 0, macID, .authenticated)) {
            $0.connectedMacIDs = [macID]
            $0.syncSelectedMacChildren(macID, .authenticated)
        }
        await store.receive(.screenshots(.contextChanged(macID: macID, connectionState: .authenticated))) {
            $0.screenshots.connectionState = .authenticated
        }
        await store.receive(.aphrodite(.libraryLoaded(macID, nil))) {
            $0.aphrodite.isLoading = false
        }
        await store.finish()
        server.stopAdvertising()

        #expect(await selections.ids.isEmpty)
        #expect(await closes.count == 0)
        #expect(await runtime.snapshot().authenticatedMacID == macID)
        try await runtime.subscribe([.darkMode])
        await server.waitUntilFinished()
    }

    @Test func duplicateAdoptionStartsOnlyOneReconnectTask() async {
        let starts = ReconnectStartRecorder()
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID(),
            reconnectStarted: { await starts.record() }
        )
        let mac = PairedMac(
            id: UUID(),
            displayName: "Studio",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )

        #expect(await runtime.adoptPairedMac(mac) == .connecting)
        #expect(await runtime.adoptPairedMac(mac) == .connecting)
        await starts.waitUntilCount(1)
        #expect(await starts.count == 1)
        await runtime.setForegrounded(false)
    }

    @Test(.timeLimit(.minutes(1)))
    func backgroundAfterAdoptionFinishesCommittedPairing() async throws {
        let macID = UUID()
        let credential = Data(repeating: 32, count: 32)
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: credential
        )
        defer { server.cancel() }
        let gate = OperationGate()
        let credentialStore = GatedCredentialStore(gate: gate)
        let closeRecorder = SessionCloseRecorder()
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: credentialStore.client,
            deviceID: UUID(),
            closeSession: { session in
                await session.close()
                await closeRecorder.record()
            }
        )
        let discovered = DiscoveredMac(
            id: macID,
            displayName: "Studio",
            endpoint: server.endpoint,
            protocolVersion: .current
        )
        let pairing = Task {
            try await runtime.prepareAndFinalizeForTest(discovered, code: "ABCDEFGH2345", deviceName: "Test iPad")
        }
        await gate.waitUntilEntered()

        let backgrounding = Task { await runtime.setForegrounded(false) }
        #expect(await credentialStore.load(macID) == nil)
        await gate.open()

        let paired = try await pairing.value
        await backgrounding.value
        #expect(paired.id == macID)
        #expect(await credentialStore.load(macID) == credential)
        #expect(await closeRecorder.count >= 1)
        #expect(await runtime.snapshot().authenticatedMacID == nil)
        await server.waitUntilFinished()
    }

    @Test(.timeLimit(.minutes(1)))
    func catalogFailureBeforeCutoverPreservesLocalState() async throws {
        let macID = UUID()
        let credential = Data(repeating: 33, count: 32)
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: credential,
            catalogRevision: 0
        )
        defer { server.cancel() }
        let persistence = RemotePersistenceClient.inMemory()
        let keychain = RemoteKeychainClient.inMemory()
        let runtime = RemoteConnectionRuntime(persistence: persistence, keychain: keychain, deviceID: UUID())
        let discovered = DiscoveredMac(
            id: macID,
            displayName: "Studio",
            endpoint: server.endpoint,
            protocolVersion: .current
        )

        await #expect(throws: RemoteProtocolError.self) {
            try await runtime.prepareAndFinalizeForTest(
                discovered,
                code: "ABCDEFGH2345",
                deviceName: "Test iPhone"
            )
        }
        #expect(try await keychain.loadCredential(macID) == nil)
        #expect(try await persistence.loadPairedMacs().isEmpty)
        #expect(await runtime.snapshot().authenticatedMacID == nil)
        await server.waitUntilFinished()
    }

    @Test(.timeLimit(.minutes(1)))
    func pairAnotherFailurePreservesAuthenticatedSessionAndSelection() async throws {
        let firstID = UUID()
        let secondID = UUID()
        let firstServer = try await PairingLoopbackServer.start(
            macID: firstID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 61, count: 32),
            stayConnected: true
        )
        let secondServer = try await PairingLoopbackServer.start(
            macID: secondID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 62, count: 32)
        )
        defer { firstServer.cancel(); secondServer.cancel() }
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID()
        )
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: firstID, displayName: "Studio", endpoint: firstServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        let firstSession = try #require(await runtime.snapshot().authenticatedSessionID)

        await #expect(throws: RemoteProtocolError.self) {
            try await runtime.prepareAndFinalizeForTest(
                .init(id: secondID, displayName: "Laptop", endpoint: secondServer.endpoint, protocolVersion: .current),
                code: "ZZZZZZZZZZZZ",
                deviceName: "Test iPhone"
            )
        }

        let snapshot = await runtime.snapshot()
        #expect(snapshot.selectedMacID == firstID)
        #expect(snapshot.authenticatedMacID == firstID)
        #expect(snapshot.authenticatedSessionID == firstSession)
        try await runtime.subscribe([])
    }

    @Test(.timeLimit(.minutes(1)))
    func pairAnotherSuccessCutsOverOnlyAfterCandidatePreflight() async throws {
        let firstID = UUID()
        let secondID = UUID()
        let firstServer = try await PairingLoopbackServer.start(
            macID: firstID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 63, count: 32),
            stayConnected: true
        )
        let secondServer = try await PairingLoopbackServer.start(
            macID: secondID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 64, count: 32),
            stayConnected: true
        )
        defer { firstServer.cancel(); secondServer.cancel() }
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID()
        )
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: firstID, displayName: "Studio", endpoint: firstServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        let firstSession = try #require(await runtime.snapshot().authenticatedSessionID)
        let eventRecorder = RemoteConnectionEventRecorder()
        let eventStream = runtime.makeConnectionEventStream()
        let eventTask = Task {
            for await event in eventStream { await eventRecorder.record(event) }
        }

        let prepared = try await runtime.preparePairing(
            .init(id: secondID, displayName: "Laptop", endpoint: secondServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        let beforeFinalize = await runtime.snapshot()
        #expect(beforeFinalize.authenticatedMacID == firstID)
        #expect(beforeFinalize.authenticatedSessionID == firstSession)
        try await runtime.subscribe([])
        #expect(await secondServer.receivedMessages.contains(.catalogRequest))
        await Task.yield()
        #expect(await eventRecorder.values.allSatisfy { event in
            switch event {
            case let .sessionStarted(id, _) where id == secondID: false
            case let .authenticated(id) where id == secondID: false
            default: true
            }
        })

        _ = try await runtime.finalizePairing(prepared.transactionID)

        let snapshot = await runtime.snapshot()
        #expect(snapshot.selectedMacID == secondID)
        #expect(snapshot.authenticatedMacID == secondID)
        #expect(snapshot.authenticatedSessionID != firstSession)
        eventTask.cancel()
        await firstServer.waitUntilFinished()
    }

    @Test(.timeLimit(.minutes(1)))
    func oldSessionActionCompletionIsRejectedAfterCommittedCutover() async throws {
        let firstID = UUID()
        let secondID = UUID()
        let firstServer = try await PairingLoopbackServer.start(
            macID: firstID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 84, count: 32),
            stayConnected: true
        )
        let secondServer = try await PairingLoopbackServer.start(
            macID: secondID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 85, count: 32),
            stayConnected: true
        )
        defer { firstServer.cancel(); secondServer.cancel() }
        let actionGate = OperationGate()
        let requestID = UUID()
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID(),
            actionDeadline: { _, _ in
                await actionGate.wait()
                return .init(requestID: requestID, result: .success(nil))
            }
        )
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: firstID, displayName: "Studio", endpoint: firstServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        let firstSessionID = try #require(await runtime.snapshot().authenticatedSessionID)
        let action = Task {
            try await runtime.send(.init(
                macID: firstID,
                sessionID: firstSessionID,
                request: .init(requestID: requestID, controlID: .darkMode, action: .trigger)
            ))
        }
        await actionGate.waitUntilEntered()

        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: secondID, displayName: "Laptop", endpoint: secondServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        await actionGate.open()

        await #expect(throws: RemoteProtocolError.self) { try await action.value }
        #expect(await runtime.snapshot().authenticatedMacID == secondID)
    }

    @Test(.timeLimit(.minutes(1)))
    func lostCommitReplyResolvesCommittedStatusIdempotently() async throws {
        let macID = UUID()
        let credential = Data(repeating: 70, count: 32)
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: credential,
            dropCommitReply: true
        )
        defer { server.cancel() }
        let persistence = RemotePersistenceClient.inMemory()
        let keychain = RemoteKeychainClient.inMemory()
        let runtime = RemoteConnectionRuntime(
            persistence: persistence,
            keychain: keychain,
            deviceID: UUID()
        )

        let prepared = try await runtime.preparePairing(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        let paired = try await runtime.finalizePairing(prepared.transactionID)

        #expect(paired.id == macID)
        #expect(await runtime.snapshot().authenticatedMacID == macID)
        #expect(try await keychain.loadCredential(macID) == credential)
        #expect(try await persistence.loadSelectedMacID() == macID)
        let messages = await server.receivedMessages
        #expect(messages.contains(.catalogRequest))
        #expect(messages.contains(.pairingCommit(.init(transactionID: prepared.transactionID))))
        #expect(messages.contains(.pairingStatusRequest(.init(transactionID: prepared.transactionID))))
        await runtime.setForegrounded(false)
        await server.waitUntilFinished()
    }

    @Test(.timeLimit(.minutes(1)))
    func freshRuntimeAbortsPersistedPreGatePairingAndRestoresPreviousSelection() async throws {
        let old = PairedMac(
            id: UUID(), displayName: "Old Mac", lastEndpointDescription: nil,
            lastConnectedAt: nil, requiresPairing: false
        )
        let candidate = PairedMac(
            id: UUID(), displayName: "New Mac", lastEndpointDescription: nil,
            lastConnectedAt: nil, requiresPairing: false
        )
        let transactionID = UUID()
        let credential = Data(repeating: 81, count: 32)
        let backingPersistence = RemotePersistenceClient.inMemory()
        let restoreCompleted = OperationGate()
        var persistence = backingPersistence
        persistence.restorePairingState = { record in
            try await backingPersistence.restorePairingState(record)
            await restoreCompleted.open()
        }
        let keychain = RemoteKeychainClient.inMemory()
        try await backingPersistence.commitPairing(old)
        try await backingPersistence.saveSelectedMacID(old.id)
        _ = try await backingPersistence.preparePairingState(
            candidate,
            transactionID,
            RemoteKeychainClient.credentialVerifier(credential)
        )
        try await keychain.saveProvisionalCredential(transactionID, credential)
        let server = try await PairingRecoveryLoopbackServer.start(
            macID: candidate.id,
            transactionID: transactionID,
            credential: credential,
            expectedResolution: .abort
        )
        defer { server.cancel() }
        let discovered = DiscoveredMac(
            id: candidate.id,
            displayName: candidate.displayName,
            endpoint: server.endpoint,
            protocolVersion: .current
        )
        let runtime = RemoteConnectionRuntime(persistence: persistence, keychain: keychain, deviceID: UUID())
        let eventRecorder = RemoteConnectionEventRecorder()
        let eventTask = Task {
            for await event in runtime.makeConnectionEventStream() {
                await eventRecorder.record(event)
            }
        }
        defer { eventTask.cancel() }

        await runtime.installDiscoveredCandidatesForTesting([discovered])
        await runtime.select(candidate)
        await server.waitUntilResolved()
        await restoreCompleted.wait()
        await eventRecorder.waitUntilPersistenceRestored()

        #expect(await server.receivedMessages == [.pairingAbort(.init(transactionID: transactionID))])
        #expect(try await backingPersistence.loadPreparedPairingState() == nil)
        #expect(try await backingPersistence.loadSelectedMacID() == old.id)
        #expect(try await keychain.loadProvisionalCredential(transactionID) == nil)
        #expect(await runtime.snapshot().selectedMacID == old.id)
        #expect(await eventRecorder.values.contains(.persistenceRestored))
    }

    @Test(.timeLimit(.minutes(1)))
    func freshRuntimeRestoresPreparedPairingOfflineWithoutDiscoveryCandidate() async throws {
        let old = PairedMac(
            id: UUID(), displayName: "Old Mac", lastEndpointDescription: nil,
            lastConnectedAt: nil, requiresPairing: false
        )
        let candidate = PairedMac(
            id: UUID(), displayName: "New Mac", lastEndpointDescription: nil,
            lastConnectedAt: nil, requiresPairing: false
        )
        let transactionID = UUID()
        let credential = Data(repeating: 82, count: 32)
        let backingPersistence = RemotePersistenceClient.inMemory()
        let restoreCompleted = OperationGate()
        var persistence = backingPersistence
        persistence.restorePairingState = { record in
            try await backingPersistence.restorePairingState(record)
            await restoreCompleted.open()
        }
        let keychain = RemoteKeychainClient.inMemory()
        try await backingPersistence.commitPairing(old)
        try await backingPersistence.saveSelectedMacID(old.id)
        _ = try await backingPersistence.preparePairingState(
            candidate,
            transactionID,
            RemoteKeychainClient.credentialVerifier(credential)
        )
        try await keychain.saveProvisionalCredential(transactionID, credential)
        let runtime = RemoteConnectionRuntime(persistence: persistence, keychain: keychain, deviceID: UUID())
        let eventRecorder = RemoteConnectionEventRecorder()
        let eventTask = Task {
            for await event in runtime.makeConnectionEventStream() {
                await eventRecorder.record(event)
            }
        }
        defer { eventTask.cancel() }

        await runtime.select(candidate)
        await restoreCompleted.wait()
        await eventRecorder.waitUntilPersistenceRestored()

        #expect(try await backingPersistence.loadPreparedPairingState() == nil)
        #expect(try await backingPersistence.loadSelectedMacID() == old.id)
        #expect(try await keychain.loadProvisionalCredential(transactionID) == nil)
        #expect(await runtime.snapshot().selectedMacID == old.id)
        #expect(await eventRecorder.values.contains(.persistenceRestored))
    }

    @Test(.timeLimit(.minutes(1)))
    func restoredPersistenceStillReconcilesAfterSelectionGenerationChanges() async throws {
        let old = PairedMac(
            id: UUID(), displayName: "Old Mac", lastEndpointDescription: nil,
            lastConnectedAt: nil, requiresPairing: false
        )
        let candidate = PairedMac(
            id: UUID(), displayName: "New Mac", lastEndpointDescription: nil,
            lastConnectedAt: nil, requiresPairing: false
        )
        let backingPersistence = RemotePersistenceClient.inMemory()
        try await backingPersistence.commitPairing(old)
        try await backingPersistence.saveSelectedMacID(old.id)
        _ = try await backingPersistence.preparePairingState(
            candidate,
            UUID(),
            RemoteKeychainClient.credentialVerifier(Data(repeating: 84, count: 32))
        )
        let restoreGate = OperationGate()
        var persistence = backingPersistence
        persistence.restorePairingState = { record in
            try await backingPersistence.restorePairingState(record)
            await restoreGate.wait()
        }
        let runtime = RemoteConnectionRuntime(
            persistence: persistence,
            keychain: .inMemory(),
            deviceID: UUID()
        )
        let eventRecorder = RemoteConnectionEventRecorder()
        let eventTask = Task {
            for await event in runtime.makeConnectionEventStream() {
                await eventRecorder.record(event)
            }
        }
        defer { eventTask.cancel() }

        await runtime.installDiscoveredCandidatesForTesting([.init(
            id: candidate.id,
            displayName: candidate.displayName,
            endpoint: .hostPort(host: .ipv4(.loopback), port: 9),
            protocolVersion: .current
        )])
        await runtime.select(candidate)
        await restoreGate.waitUntilEntered()
        await runtime.select(nil)
        await restoreGate.open()
        await eventRecorder.waitUntilPersistenceRestored()

        #expect(try await backingPersistence.loadSelectedMacID() == old.id)
        #expect(await runtime.snapshot().selectedMacID == nil)
        #expect(await eventRecorder.values.filter { $0 == .persistenceRestored }.count == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func freshRuntimeCommitsPersistedPostGatePairingThroughStatusAndPublishesOnce() async throws {
        let candidate = PairedMac(
            id: UUID(), displayName: "New Mac", lastEndpointDescription: nil,
            lastConnectedAt: nil, requiresPairing: false
        )
        let transactionID = UUID()
        let credential = Data(repeating: 82, count: 32)
        let persistence = RemotePersistenceClient.inMemory()
        let keychain = RemoteKeychainClient.inMemory()
        _ = try await persistence.preparePairingState(
            candidate,
            transactionID,
            RemoteKeychainClient.credentialVerifier(credential)
        )
        try await persistence.adoptPreparedPairingState(transactionID)
        try await keychain.saveProvisionalCredential(transactionID, credential)
        let server = try await PairingRecoveryLoopbackServer.start(
            macID: candidate.id,
            transactionID: transactionID,
            credential: credential,
            expectedResolution: .commit
        )
        defer { server.cancel() }
        let discovered = DiscoveredMac(
            id: candidate.id,
            displayName: candidate.displayName,
            endpoint: server.endpoint,
            protocolVersion: .current
        )
        let runtime = RemoteConnectionRuntime(persistence: persistence, keychain: keychain, deviceID: UUID())
        let recorder = RemoteConnectionEventRecorder()
        let stream = runtime.makeConnectionEventStream()
        let eventTask = Task {
            for await event in stream { await recorder.record(event) }
        }

        await runtime.installDiscoveredCandidatesForTesting([discovered])
        await runtime.select(candidate)
        await recorder.waitUntilAuthenticated(candidate.id)

        #expect(await server.receivedMessages == [
            .pairingStatusRequest(.init(transactionID: transactionID)),
            .pairingCommit(.init(transactionID: transactionID)),
            .catalogRequest,
        ])
        #expect(try await persistence.loadPreparedPairingState() == nil)
        #expect(try await persistence.loadSelectedMacID() == candidate.id)
        #expect(try await keychain.loadCredential(candidate.id) == credential)
        #expect(try await keychain.loadProvisionalCredential(transactionID) == nil)
        let published = await recorder.values.filter {
            if case let .authenticated(id) = $0 { return id == candidate.id }
            return false
        }
        #expect(published.count == 1)
        #expect(await runtime.snapshot().authenticatedMacID == candidate.id)

        eventTask.cancel()
        await runtime.setForegrounded(false)
    }

    @Test(.timeLimit(.minutes(1)))
    func cancellingSuspendedCandidatePreflightLeavesActiveSessionUntouched() async throws {
        let firstID = UUID()
        let secondID = UUID()
        let firstServer = try await PairingLoopbackServer.start(
            macID: firstID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 65, count: 32),
            stayConnected: true
        )
        let preflight = OperationGate()
        let secondServer = try await PairingLoopbackServer.start(
            macID: secondID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 66, count: 32),
            stayConnected: true,
            catalogGate: preflight
        )
        defer { firstServer.cancel(); secondServer.cancel() }
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID()
        )
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: firstID, displayName: "Studio", endpoint: firstServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        let firstSession = try #require(await runtime.snapshot().authenticatedSessionID)
        let candidate = Task {
            try await runtime.prepareAndFinalizeForTest(
                .init(id: secondID, displayName: "Laptop", endpoint: secondServer.endpoint, protocolVersion: .current),
                code: "ABCDEFGH2345",
                deviceName: "Test iPhone"
            )
        }
        await preflight.waitUntilEntered()

        await runtime.abortPairing(nil)
        await preflight.open()
        await #expect(throws: CancellationError.self) { try await candidate.value }

        let snapshot = await runtime.snapshot()
        #expect(snapshot.selectedMacID == firstID)
        #expect(snapshot.authenticatedMacID == firstID)
        #expect(snapshot.authenticatedSessionID == firstSession)
    }

    @Test(.timeLimit(.minutes(1)))
    func cancellingAfterDurableCandidateSaveRollsBackWithoutLateCutover() async throws {
        let firstID = UUID()
        let secondID = UUID()
        let firstServer = try await PairingLoopbackServer.start(
            macID: firstID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 67, count: 32),
            stayConnected: true
        )
        let secondCredential = Data(repeating: 68, count: 32)
        let secondServer = try await PairingLoopbackServer.start(
            macID: secondID,
            code: "ABCDEFGH2345",
            credential: secondCredential,
            stayConnected: true
        )
        defer { firstServer.cancel(); secondServer.cancel() }
        let persistence = RemotePersistenceClient.inMemory()
        let keychain = RemoteKeychainClient.inMemory()
        let durableCommit = SecondHookGate()
        let runtime = RemoteConnectionRuntime(
            persistence: persistence,
            keychain: keychain,
            deviceID: UUID(),
            pairingDurableCommitCompleted: { await durableCommit.waitIfSecond() }
        )
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: firstID, displayName: "Studio", endpoint: firstServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        let firstSession = try #require(await runtime.snapshot().authenticatedSessionID)
        let candidate = Task {
            try await runtime.prepareAndFinalizeForTest(
                .init(id: secondID, displayName: "Laptop", endpoint: secondServer.endpoint, protocolVersion: .current),
                code: "ABCDEFGH2345",
                deviceName: "Test iPhone"
            )
        }
        await durableCommit.waitUntilSecondEntered()
        let persisted = try #require(try await persistence.loadPreparedPairingState())
        #expect(try await keychain.loadProvisionalCredential(persisted.transactionID) == secondCredential)
        #expect(try await keychain.loadCredential(secondID) == nil)
        #expect(try await persistence.loadPairedMacs().contains { $0.id == secondID })
        #expect(try await persistence.loadSelectedMacID() == secondID)

        await runtime.abortPairing(nil)
        await durableCommit.open()
        await #expect(throws: CancellationError.self) { try await candidate.value }

        #expect(try await keychain.loadCredential(secondID) == nil)
        #expect(try await keychain.loadProvisionalCredential(persisted.transactionID) == nil)
        #expect(try await persistence.loadPairedMacs().contains { $0.id == secondID } == false)
        #expect(try await persistence.loadSelectedMacID() == firstID)
        let snapshot = await runtime.snapshot()
        #expect(snapshot.authenticatedMacID == firstID)
        #expect(snapshot.authenticatedSessionID == firstSession)
        #expect(await runtime.snapshot() == snapshot)
    }

    @Test(.timeLimit(.minutes(1)))
    func retryingAbortAfterLocalRestoreFailureCompletesWithoutSecondRemoteClose() async throws {
        let macID = UUID()
        let credential = Data(repeating: 83, count: 32)
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: credential,
            stayConnected: true
        )
        defer { server.cancel() }
        let backingPersistence = RemotePersistenceClient.inMemory()
        let restore = FailOncePairingRestore(backing: backingPersistence)
        var persistence = backingPersistence
        persistence.restorePairingState = { try await restore.call($0) }
        let keychain = RemoteKeychainClient.inMemory()
        let closes = SessionCloseRecorder()
        let runtime = RemoteConnectionRuntime(
            persistence: persistence,
            keychain: keychain,
            deviceID: UUID(),
            closeSession: { session in
                await session.close()
                await closes.record()
            }
        )
        let prepared = try await runtime.preparePairing(
            .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )

        await runtime.abortPairing(prepared.transactionID)
        #expect(try await backingPersistence.loadPreparedPairingState()?.transactionID == prepared.transactionID)
        #expect(await closes.count == 1)

        await runtime.abortPairing(prepared.transactionID)
        #expect(try await backingPersistence.loadPreparedPairingState() == nil)
        #expect(try await keychain.loadProvisionalCredential(prepared.transactionID) == nil)
        #expect(await closes.count == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func unresolvedRollbackRejectsSupersessionThenAllowsPrepareAfterRetry() async throws {
        let firstID = UUID()
        let firstCredential = Data(repeating: 86, count: 32)
        let firstServer = try await PairingLoopbackServer.start(
            macID: firstID,
            code: "ABCDEFGH2345",
            credential: firstCredential,
            stayConnected: true
        )
        defer { firstServer.cancel() }
        let backingPersistence = RemotePersistenceClient.inMemory()
        let restore = ControllablePairingRestore(backing: backingPersistence)
        var persistence = backingPersistence
        persistence.restorePairingState = { try await restore.call($0) }
        let keychain = RemoteKeychainClient.inMemory()
        let runtime = RemoteConnectionRuntime(
            persistence: persistence,
            keychain: keychain,
            deviceID: UUID()
        )
        let first = try await runtime.preparePairing(
            .init(id: firstID, displayName: "First", endpoint: firstServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        await runtime.abortPairing(first.transactionID)
        #expect(try await backingPersistence.loadPreparedPairingState()?.transactionID == first.transactionID)

        let blockedID = UUID()
        let blockedServer = try await PairingLoopbackServer.start(
            macID: blockedID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 87, count: 32)
        )
        defer { blockedServer.cancel() }
        await #expect(throws: RemoteProtocolError.self) {
            try await runtime.preparePairing(
                .init(id: blockedID, displayName: "Blocked", endpoint: blockedServer.endpoint, protocolVersion: .current),
                code: "ABCDEFGH2345",
                deviceName: "Test iPhone"
            )
        }
        #expect(await blockedServer.receivedMessages.isEmpty)
        #expect(try await backingPersistence.loadPreparedPairingState()?.transactionID == first.transactionID)

        await restore.allowRestoration()
        await runtime.abortPairing(first.transactionID)
        #expect(try await backingPersistence.loadPreparedPairingState() == nil)

        let allowedID = UUID()
        let allowedServer = try await PairingLoopbackServer.start(
            macID: allowedID,
            code: "ABCDEFGH2345",
            credential: Data(repeating: 88, count: 32),
            stayConnected: true
        )
        defer { allowedServer.cancel() }
        let allowed = try await runtime.preparePairing(
            .init(id: allowedID, displayName: "Allowed", endpoint: allowedServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        #expect(allowed.mac.id == allowedID)
        await runtime.abortPairing(allowed.transactionID)
    }

    @Test(.timeLimit(.minutes(1)))
    func rePairDuringLiveRevocationCloseCannotDeleteReplacementCredential() async throws {
        let macID = UUID()
        let oldCredential = Data(repeating: 41, count: 32)
        let newCredential = Data(repeating: 42, count: 32)
        let oldServer = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: oldCredential,
            sendRevocationAfterCatalog: true
        )
        defer { oldServer.cancel() }
        let closeGate = OperationGate()
        let credentialStore = ObservedCredentialStore()
        let persistence = RemotePersistenceClient.inMemory()
        let runtime = RemoteConnectionRuntime(
            persistence: persistence,
            keychain: credentialStore.client,
            deviceID: UUID(),
            closeSession: { session in
                await closeGate.wait()
                await session.close()
            }
        )
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: oldServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        await closeGate.waitUntilEntered()

        let newServer = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: newCredential
        )
        defer { newServer.cancel() }
        _ = try await runtime.prepareAndFinalizeForTest(
            .init(id: macID, displayName: "Studio", endpoint: newServer.endpoint, protocolVersion: .current),
            code: "ABCDEFGH2345",
            deviceName: "Test iPhone"
        )
        await closeGate.open()
        await credentialStore.waitForConditionalDelete()

        #expect(await credentialStore.load(macID) == newCredential)
        #expect(try await persistence.loadPairedMacs().first?.requiresPairing == false)
        await oldServer.waitUntilFinished()
        await newServer.waitUntilFinished()
    }

    @Test(.timeLimit(.minutes(1)), arguments: LocalMutationRace.allCases)
    func pairingAndRevocationUseOneFIFOTransactionBoundary(race: LocalMutationRace) async throws {
        let macID = UUID()
        let oldCredential = Data(repeating: 51, count: 32)
        let newCredential = Data(repeating: 52, count: 32)
        let saveGate = OperationGate()
        let deleteGate = OperationGate()
        if race.revocationFirst { await saveGate.open() }
        else { await deleteGate.open() }
        let credentialStore = MutationGatedCredentialStore(
            initial: [macID: oldCredential],
            saveGate: saveGate,
            deleteGate: deleteGate
        )
        let persistence = RemotePersistenceClient.inMemory()
        try await persistence.upsertPairedMac(.init(
            id: macID,
            displayName: "Studio",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        ))
        let runtime = RemoteConnectionRuntime(
            persistence: persistence,
            keychain: credentialStore.client,
            deviceID: UUID()
        )
        let server = try await PairingLoopbackServer.start(
            macID: macID,
            code: "ABCDEFGH2345",
            credential: newCredential
        )
        defer { server.cancel() }
        let discovered = DiscoveredMac(
            id: macID,
            displayName: "Studio",
            endpoint: server.endpoint,
            protocolVersion: .current
        )

        if race.revocationFirst {
            let revocation = Task {
                await runtime.enqueueRevocationForTesting(
                    macID: macID,
                    credential: oldCredential,
                    source: race.source
                )
            }
            await deleteGate.waitUntilEntered()
            let pairing = Task {
                try await runtime.prepareAndFinalizeForTest(discovered, code: "ABCDEFGH2345", deviceName: "Test iPhone")
            }
            await deleteGate.open()
            await revocation.value
            _ = try await pairing.value
        } else {
            let pairing = Task {
                try await runtime.prepareAndFinalizeForTest(discovered, code: "ABCDEFGH2345", deviceName: "Test iPhone")
            }
            await saveGate.waitUntilEntered()
            let revocation = Task {
                await runtime.enqueueRevocationForTesting(
                    macID: macID,
                    credential: oldCredential,
                    source: race.source
                )
            }
            await saveGate.open()
            _ = try await pairing.value
            await revocation.value
        }

        #expect(await credentialStore.load(macID) == newCredential)
        #expect(await credentialStore.conditionalDeleteAttempts <= 1)
        #expect(try await persistence.loadPairedMacs().first?.requiresPairing == false)
        await server.waitUntilFinished()
    }

    @Test func duplicateClaimedMacIDsHaveDeterministicCandidateOrder() {
        let id = UUID()
        let first = DiscoveredMac(
            id: id,
            displayName: "Studio",
            endpoint: .hostPort(host: "192.168.1.20", port: 19420),
            protocolVersion: .current
        )
        let second = DiscoveredMac(
            id: id,
            displayName: "Spoof",
            endpoint: .hostPort(host: "192.168.1.10", port: 19420),
            protocolVersion: .current
        )

        let forward = RemoteConnectionRuntime.orderedCandidates([first, second])
        let reverse = RemoteConnectionRuntime.orderedCandidates([second, first])

        #expect(forward == reverse)
        #expect(forward.count == 2)
    }

    @Test func candidateCapsEvictionAndPreferredEndpointAreDeterministic() {
        let id = UUID()
        let candidates = (0..<12).map { index in
            DiscoveredMac(
                id: id,
                displayName: "Candidate \(index)",
                endpoint: .hostPort(host: NWEndpoint.Host("192.168.1.\(index + 1)"), port: 19420),
                protocolVersion: .current
            )
        }
        let preferred = String(describing: candidates[11].endpoint)

        let forward = RemoteConnectionRuntime.boundedCandidates(
            candidates,
            preferredEndpoints: [id: preferred]
        )
        let reverse = RemoteConnectionRuntime.boundedCandidates(
            candidates.reversed(),
            preferredEndpoints: [id: preferred]
        )

        #expect(forward[id]?.count == RemoteConnectionRuntime.maximumCandidatesPerMac)
        let forwardKeys = Set(forward[id]?.keys.map { $0 } ?? [])
        let reverseKeys = Set(reverse[id]?.keys.map { $0 } ?? [])
        #expect(forwardKeys == reverseKeys)
        #expect(forward[id]?[preferred] != nil)
        #expect(RemoteConnectionRuntime.orderedCandidates(
            forward[id]?.values.map { $0 } ?? [],
            preferredEndpointDescription: preferred
        ).first?.endpoint == candidates[11].endpoint)
    }

    @Test func candidateSetChangeDetectsRealEndpointWhileSpoofPersists() {
        let id = UUID()
        let spoof = DiscoveredMac(
            id: id,
            displayName: "Spoof",
            endpoint: .hostPort(host: "192.168.1.10", port: 19420),
            protocolVersion: .current
        )
        let real = DiscoveredMac(
            id: id,
            displayName: "Studio",
            endpoint: .hostPort(host: "192.168.1.20", port: 19420),
            protocolVersion: .current
        )
        let spoofKey = String(describing: spoof.endpoint)
        let realKey = String(describing: real.endpoint)

        #expect(RemoteConnectionRuntime.candidateSetChanged(
            previous: [spoofKey: spoof],
            updated: [spoofKey: spoof, realKey: real]
        ))
    }

    @Test func globalCandidateCapIsEnforcedAcrossClaimedMacIDs() {
        let candidates = (0..<80).map { index in
            DiscoveredMac(
                id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index / 8))!,
                displayName: "Candidate \(index)",
                endpoint: .hostPort(
                    host: NWEndpoint.Host("10.0.\(index / 250).\(index % 250 + 1)"),
                    port: 19420
                ),
                protocolVersion: .current
            )
        }

        let bounded = RemoteConnectionRuntime.boundedCandidates(candidates)

        #expect(bounded.values.reduce(0) { $0 + $1.count } == RemoteConnectionRuntime.maximumCandidatesGlobally)
    }

    @Test func selectedMacKeepsCandidatesWhenAttackerUUIDsExhaustGlobalCapacity() {
        let selectedID = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!
        let selected = (0..<3).map { index in
            DiscoveredMac(
                id: selectedID,
                displayName: "Selected \(index)",
                endpoint: .hostPort(host: NWEndpoint.Host("192.168.50.\(index + 10)"), port: 19420),
                protocolVersion: .current
            )
        }
        let attackers = (0..<80).map { index in
            DiscoveredMac(
                id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!,
                displayName: "Spoof \(index)",
                endpoint: .hostPort(host: NWEndpoint.Host("10.1.0.\(index + 1)"), port: 19420),
                protocolVersion: .current
            )
        }
        let previousEndpoint = String(describing: selected[0].endpoint)

        let bounded = RemoteConnectionRuntime.boundedCandidates(
            attackers + selected,
            preferredEndpoints: [selectedID: previousEndpoint],
            selectedMacID: selectedID
        )

        #expect(bounded[selectedID]?.count == selected.count)
        #expect(bounded[selectedID]?[previousEndpoint] != nil)
        #expect(bounded.keys.filter { $0 != selectedID }.count == RemoteConnectionRuntime.maximumCandidatesGlobally - selected.count)
    }

    @Test func staleSameMacSessionCallbacksAreRejected() {
        let macID = UUID()
        let oldToken = UUID()
        let currentToken = UUID()

        #expect(!RemoteConnectionRuntime.isCurrentSession(
            selectedMacID: macID,
            currentToken: currentToken,
            eventMacID: macID,
            eventToken: oldToken
        ))
        #expect(RemoteConnectionRuntime.isCurrentSession(
            selectedMacID: macID,
            currentToken: currentToken,
            eventMacID: macID,
            eventToken: currentToken
        ))
        #expect(!RemoteConnectionRuntime.shouldClearSession(
            currentToken: currentToken,
            failedToken: oldToken
        ))
        #expect(RemoteConnectionRuntime.shouldClearSession(
            currentToken: currentToken,
            failedToken: currentToken
        ))
    }

    @Test func discoveryStreamOwnsBrowserLifecycle() async {
        let recorder = StreamLifecycleRecorder()
        let hub = RemoteStreamHub<DiscoveryEvent>()
        let stream = hub.stream(
            bufferingPolicy: .bufferingNewest(1),
            onFirstSubscriber: { recorder.recordStart() },
            onNoSubscribers: { recorder.recordStop() }
        )

        #expect(hub.subscriberCount == 1)
        #expect(recorder.values == (starts: 1, stops: 0))

        let consumer = Task {
            for await _ in stream {}
        }
        consumer.cancel()
        await consumer.value

        #expect(hub.subscriberCount == 0)
        #expect(recorder.values == (starts: 1, stops: 1))
    }

    @Test func discoveryRequestsBonjourTXTRecords() {
        guard case let .bonjourWithTXTRecord(type, domain) = RemoteConnectionRuntime.discoveryDescriptor else {
            Issue.record("Discovery must request TXT metadata used to identify and validate Macs")
            return
        }

        #expect(type == "_onlyswitch._tcp")
        #expect(domain == nil)
    }

    @Test func selectedMacKeepsDiscoveryActiveWithoutPairingSubscriber() {
        #expect(RemoteConnectionRuntime.needsDiscovery(
            subscriberCount: 0,
            selectedMacID: UUID()
        ))
    }

    @Test func selectedMacOwnsBrowserAcrossStreamAndAppLifecycle() async {
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID()
        )
        let selectedMac = PairedMac(
            id: UUID(),
            displayName: "Studio",
            lastEndpointDescription: nil,
            lastConnectedAt: nil,
            requiresPairing: false
        )

        await runtime.select(selectedMac)
        #expect((await runtime.lifecycleSnapshot).ownsBrowser)

        let consumerGate = OperationGate()
        let discovery = runtime.makeDiscoveryStream()
        let consumer = Task {
            await consumerGate.wait()
            for await _ in discovery {}
        }
        await consumerGate.waitUntilEntered()
        consumer.cancel()
        await consumerGate.open()
        await consumer.value
        await runtime.stopDiscoveryIfUnused()

        #expect((await runtime.lifecycleSnapshot).ownsBrowser)

        await runtime.setForegrounded(false)
        var snapshot = await runtime.lifecycleSnapshot
        #expect(snapshot.foregrounded == false)
        #expect(snapshot.ownsBrowser == false)

        await runtime.setForegrounded(true)
        snapshot = await runtime.lifecycleSnapshot
        #expect(snapshot.foregrounded)
        #expect(snapshot.ownsBrowser)

        await runtime.select(nil)
        #expect((await runtime.lifecycleSnapshot).ownsBrowser == false)
    }

    @Test func discoveryStopsOnlyWithoutSubscribersOrSelection() {
        #expect(RemoteConnectionRuntime.needsDiscovery(
            subscriberCount: 1,
            selectedMacID: nil
        ))
        #expect(!RemoteConnectionRuntime.needsDiscovery(
            subscriberCount: 0,
            selectedMacID: nil
        ))
    }

    @Test func browserRestartBackoffIsBounded() {
        #expect(RemoteConnectionRuntime.browserRetryDelay(failureCount: 0) == .milliseconds(500))
        #expect(RemoteConnectionRuntime.browserRetryDelay(failureCount: 2) == .seconds(2))
        #expect(RemoteConnectionRuntime.browserRetryDelay(failureCount: 99) == .seconds(8))
    }

    @Test func foregroundWinsWhileBackgroundCleanupIsSuspended() async {
        let gate = OperationGate()
        let runtime = RemoteConnectionRuntime(
            persistence: .inMemory(),
            keychain: .inMemory(),
            deviceID: UUID(),
            backgroundCleanup: { await gate.wait() }
        )
        let discovery = runtime.makeDiscoveryStream()
        let background = Task { await runtime.setForegrounded(false) }
        await gate.waitUntilEntered()

        await runtime.setForegrounded(true)
        await gate.open()
        await background.value

        let snapshot = await runtime.lifecycleSnapshot
        #expect(snapshot.foregrounded)
        #expect(snapshot.ownsBrowser)
        _ = discovery
    }

    @Test func backgroundAndNewerPairingInvalidatePendingCommit() {
        let old = UUID()
        let newer = UUID()

        #expect(!RemoteConnectionRuntime.mayCommitPairing(
            activeToken: old,
            candidateToken: old,
            currentGeneration: 4,
            expectedGeneration: 4,
            foregrounded: false
        ))
        #expect(!RemoteConnectionRuntime.mayCommitPairing(
            activeToken: newer,
            candidateToken: old,
            currentGeneration: 5,
            expectedGeneration: 4,
            foregrounded: true
        ))
        #expect(RemoteConnectionRuntime.mayCommitPairing(
            activeToken: old,
            candidateToken: old,
            currentGeneration: 4,
            expectedGeneration: 4,
            foregrounded: true
        ))
    }

    @Test func genericAuthenticationFailureIsNotAuthoritativeRevocation() {
        let generic = RemoteMessage.sessionError(.init(code: .authenticationFailed, message: "Authentication failed"))

        #expect(!RemoteConnectionRuntime.isAuthoritativeRevocation(generic))
        #expect(RemoteConnectionRuntime.isAuthoritativeRevocation(.credentialRevoked))
    }

    /// Authenticated 1.x loopback session with a scripted Mac side, built like `brightnessMessagesRequireProtocolEight`.
    /// After the script returns, the server waits for the client to close the connection.
    private func withScreenshotLoopback(
        minor: UInt16 = 9,
        server script: @escaping @Sendable (RemoteConnectionIO, RemoteSessionCrypto) async throws -> Void,
        client: (RemoteClientSession, AsyncStream<RemoteMessage>) async throws -> Void
    ) async throws {
        let macID = UUID()
        let credential = Data(repeating: 22, count: 32)
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, connectionContinuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        listener.newConnectionHandler = { connectionContinuation.yield($0) }
        try await start(listener)
        defer {
            connectionContinuation.finish()
            listener.cancel()
        }
        let port = try #require(listener.port)
        let server = Task {
            var iterator = connections.makeAsyncIterator()
            let connection = try #require(await iterator.next())
            let io = RemoteConnectionIO(connection: connection)
            try await io.start()
            guard case let .clientHello(hello)? = (try await io.receive()).plaintext else {
                throw TestProtocolError.unexpectedMessage
            }
            let key = P256.KeyAgreement.PrivateKey()
            let serverHello = ServerHello(
                version: .init(major: 1, minor: minor),
                macID: macID,
                macName: "Studio",
                ephemeralPublicKey: key.publicKey.rawRepresentation,
                challenge: Data(repeating: 9, count: 32)
            )
            try await io.send(.plaintext(.serverHello(serverHello)))
            let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
            let crypto = try makeServerCrypto(key: key, hello: hello, credential: credential, transcript: transcript)
            guard case .authenticationProof = try await receiveEncrypted(io: io, crypto: crypto) else {
                throw TestProtocolError.unexpectedMessage
            }
            try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                sessionID: UUID(),
                catalogRevision: 1
            ))))))
            try await script(io, crypto)
            _ = try? await io.receive()
            await io.cancel()
        }
        let (events, eventContinuation) = AsyncStream.makeStream(of: RemoteMessage.self)
        let session = try await RemoteClientSession.authenticate(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            expectedMacID: macID,
            credential: credential,
            deviceID: UUID(),
            deviceName: "Test iPad",
            event: { eventContinuation.yield($0) }
        )
        session.startReceiving()
        do {
            try await client(session, events)
        } catch {
            await session.close()
            server.cancel()
            throw error
        }
        await session.close()
        eventContinuation.finish()
        try await server.value
    }

    private func start(_ listener: NWListener) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let startContinuation = ListenerStartContinuation(continuation)
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready: startContinuation.resume()
                    case let .failed(error): startContinuation.resume(throwing: error)
                    case .cancelled: startContinuation.resume(throwing: CancellationError())
                    default: break
                    }
                }
                listener.start(queue: .global(qos: .userInitiated))
            }
        } onCancel: {
            listener.cancel()
        }
    }

    private func makeServerCrypto(
        key: P256.KeyAgreement.PrivateKey,
        hello: ClientHello,
        credential: Data,
        transcript: Data
    ) throws -> RemoteSessionCrypto {
        let keys = try RemoteSessionCrypto.deriveSessionKeys(
            role: .server,
            privateKey: key,
            peerPublicKey: hello.ephemeralPublicKey,
            credential: credential,
            transcript: transcript
        )
        return RemoteSessionCrypto(sendKey: keys.send, receiveKey: keys.receive, noncePrefix: 123)
    }

    private func receiveEncrypted(io: RemoteConnectionIO, crypto: RemoteSessionCrypto) async throws -> RemoteMessage {
        let packet = try await io.receive()
        guard let encrypted = packet.encrypted else { throw TestProtocolError.unexpectedMessage }
        return try crypto.open(encrypted)
    }
}

private struct HeldTransfer {
    let macID: UUID
    let server: PairingLoopbackServer
    let runtime: RemoteConnectionRuntime
    let gate: OperationGate
    let backgroundTasks: BackgroundTaskRecorder
    let closes: SessionCloseCounter
    let sessionID: UUID
    let original: Data
    let fetch: Task<RemoteScreenshotImagePayload, any Swift.Error>
}

/// Pairs with a loopback Mac that holds its reply to the first original request until `gate` opens.
private func makeHeldTransfer(
    gracePeriod: Duration = .seconds(30),
    saveGate: OperationGate? = nil
) async throws -> HeldTransfer {
    let macID = UUID()
    let original = Data(repeating: 5, count: 2_048)
    let gate = OperationGate()
    let server = try await PairingLoopbackServer.start(
        macID: macID,
        code: "ABCDEFGH2345",
        credential: Data(repeating: 75, count: 32),
        stayConnected: true,
        screenshotImageData: original,
        screenshotImageGate: gate
    )
    let backgroundTasks = BackgroundTaskRecorder()
    let closes = SessionCloseCounter()
    let runtime = RemoteConnectionRuntime(
        persistence: .inMemory(),
        keychain: .inMemory(),
        deviceID: UUID(),
        closeSession: { session in
            closes.increment()
            await session.close()
        },
        backgroundTasks: backgroundTasks.client,
        backgroundTransferGracePeriod: gracePeriod
    )
    _ = try await runtime.prepareAndFinalizeForTest(
        .init(id: macID, displayName: "Studio", endpoint: server.endpoint, protocolVersion: .current),
        code: "ABCDEFGH2345",
        deviceName: "Test iPhone"
    )
    try await runtime.setScreenshotsStreaming(true)
    let sessionID = try #require(await runtime.snapshot().authenticatedSessionID)
    let received = LockIsolated<RemoteScreenshotImagePayload?>(nil)
    let fetch = Task {
        // As RemoteScreenshotImageClient does: the hold spans the fetch and the cache write.
        _ = try await runtime.withBackgroundTransferHold {
            let payload = try await runtime.fetchScreenshotImage(.init(
                macID: macID,
                request: .init(requestID: UUID(), itemID: UUID(), revision: 0)
            ))
            received.setValue(payload)
            if let saveGate { await saveGate.wait() }
            return URL(fileURLWithPath: "/tmp/held.png")
        }
        return try #require(received.value)
    }
    await gate.waitUntilEntered()
    return HeldTransfer(
        macID: macID,
        server: server,
        runtime: runtime,
        gate: gate,
        backgroundTasks: backgroundTasks,
        closes: closes,
        sessionID: sessionID,
        original: original,
        fetch: fetch
    )
}

private func waitUntil(_ condition: @Sendable () async -> Bool) async -> Bool {
    for _ in 0..<500 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}

private final class BackgroundTaskRecorder: @unchecked Sendable {
    struct Values: Equatable {
        var began: Int
        var ended: Int
    }

    private let lock = NSLock()
    private var began = 0
    private var ended = 0
    private var expirations: [@Sendable () -> Void] = []

    var values: Values { lock.withLock { Values(began: began, ended: ended) } }

    var client: RemoteBackgroundTaskClient {
        RemoteBackgroundTaskClient(
            begin: { _, expired in
                self.lock.withLock {
                    self.began += 1
                    self.expirations.append(expired)
                    return RemoteBackgroundTaskClient.Token(rawValue: self.began)
                }
            },
            end: { _ in self.lock.withLock { self.ended += 1 } }
        )
    }

    /// Simulates iOS ending the allowance: the system has already ended those tasks.
    func expireAll() {
        let handlers = lock.withLock {
            defer { expirations.removeAll() }
            return expirations
        }
        handlers.forEach { $0() }
    }
}

private final class SessionCloseCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func increment() { lock.withLock { value += 1 } }
}

private extension RemoteConnectionRuntime {
    func prepareAndFinalizeForTest(
        _ mac: DiscoveredMac,
        code: String,
        deviceName: String
    ) async throws -> PairedMac {
        let prepared = try await preparePairing(mac, code: code, deviceName: deviceName)
        return try await finalizePairing(prepared.transactionID)
    }
}

private enum TestProtocolError: Swift.Error { case unexpectedMessage }
private enum ConnectionStorageError: Swift.Error, Equatable { case metadata, catalog }

enum OfflineRevocationProofMode: Sendable {
    case valid
    case replayedTranscript
    case invalid
}

enum LocalMutationRace: CaseIterable, Sendable {
    case liveRevocationFirst
    case livePairingFirst
    case offlineRevocationFirst
    case offlinePairingFirst

    var source: RemoteConnectionRuntime.LocalRevocationSource {
        switch self {
        case .liveRevocationFirst, .livePairingFirst: .live
        case .offlineRevocationFirst, .offlinePairingFirst: .offline
        }
    }

    var revocationFirst: Bool {
        switch self {
        case .liveRevocationFirst, .offlineRevocationFirst: true
        case .livePairingFirst, .offlinePairingFirst: false
        }
    }
}

private enum ConnectionOperation: Equatable, Sendable {
    case connect(UUID)
    case disconnect(UUID)
    case connectBeforePreviousFinished
}

private actor ConnectionOperationRecorder {
    private(set) var events: [ConnectionOperation] = []
    func record(_ event: ConnectionOperation) { events.append(event) }
}

private actor OperationGate {
    private var isOpen = false
    private var waiter: CheckedContinuation<Void, Never>?
    private var enteredWaiter: CheckedContinuation<Void, Never>?
    private var entered = false
    var opened: Bool { isOpen }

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

private final class StreamLifecycleRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var starts = 0
    private var stops = 0

    var values: (starts: Int, stops: Int) {
        lock.withLock { (starts, stops) }
    }

    func recordStart() {
        lock.withLock { starts += 1 }
    }

    func recordStop() {
        lock.withLock { stops += 1 }
    }
}

private final class ListenerStartContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Swift.Error>?

    init(_ continuation: CheckedContinuation<Void, Swift.Error>) {
        self.continuation = continuation
    }

    func resume() {
        take()?.resume()
    }

    func resume(throwing error: Swift.Error) {
        take()?.resume(throwing: error)
    }

    private func take() -> CheckedContinuation<Void, Swift.Error>? {
        lock.withLock {
            defer { continuation = nil }
            return continuation
        }
    }
}

private final class PairingLoopbackServer: @unchecked Sendable {
    let endpoint: NWEndpoint
    private let listener: NWListener
    private let task: Task<Void, Never>
    private let messages: PairingMessageRecorder
    private let connections: PairingConnectionRegistry

    private init(
        endpoint: NWEndpoint,
        listener: NWListener,
        task: Task<Void, Never>,
        messages: PairingMessageRecorder,
        connections: PairingConnectionRegistry
    ) {
        self.endpoint = endpoint
        self.listener = listener
        self.task = task
        self.messages = messages
        self.connections = connections
    }

    static func start(
        macID: UUID,
        code: String,
        credential: Data,
        sendRevocationAfterCatalog: Bool = false,
        stayConnected: Bool = false,
        catalogRevision: UInt64 = 1,
        catalogGate: OperationGate? = nil,
        dropCommitReply: Bool = false,
        awaitOneMessageAfterCommit: Bool = false,
        brightnessSnapshotOnSubscribe: RemoteBrightnessSnapshot? = nil,
        menuBarSpacingSnapshotOnSubscribe: RemoteMenuBarSpacingSnapshot? = nil,
        homeAssistantEntitiesOnSubscribe: [RemoteHomeAssistantEntity]? = nil,
        skywalkStateOnBegin: RemoteSkywalkVoiceState? = nil,
        screenshotsLibraryOnSubscribe: RemoteScreenshotLibrary? = nil,
        screenshotImageData: Data? = nil,
        screenshotImageGate: OperationGate? = nil
    ) async throws -> PairingLoopbackServer {
        let listener = try NWListener(using: .tcp, on: .any)
        let (connections, continuation) = AsyncStream.makeStream(
            of: NWConnection.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        let connectionRegistry = PairingConnectionRegistry()
        listener.newConnectionHandler = {
            connectionRegistry.add($0)
            continuation.yield($0)
        }
        try await startListener(listener)
        let port = try #require(listener.port)
        let messages = PairingMessageRecorder()
        let task = Task {
            defer { continuation.finish() }
            do {
                var iterator = connections.makeAsyncIterator()
                guard let connection = await iterator.next() else { return }
                let io = RemoteConnectionIO(connection: connection)
                try await io.start()
                guard case let .clientHello(hello)? = (try await io.receive()).plaintext else { return }
                let key = P256.KeyAgreement.PrivateKey()
                let serverHello = ServerHello(
                    version: .current,
                    macID: macID,
                    macName: "Studio",
                    ephemeralPublicKey: key.publicKey.rawRepresentation,
                    challenge: Data(repeating: 3, count: 32)
                )
                try await io.send(.plaintext(.serverHello(serverHello)))
                guard (try await io.receive()).plaintext == .pairingRequest,
                      case .pairingProof? = (try await io.receive()).plaintext else { return }
                let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
                let pairingCrypto = try makeCrypto(
                    key: key,
                    hello: hello,
                    credential: Data(code.utf8),
                    transcript: transcript
                )
                let transactionID = UUID()
                try await io.send(.encrypted(try pairingCrypto.seal(.pairingPrepared(.init(
                    transactionID: transactionID,
                    macID: macID,
                    credential: credential,
                    catalogRevision: 1,
                    expiresAt: Date().addingTimeInterval(30)
                )))))
                let sessionCrypto = try makeCrypto(
                    key: key,
                    hello: hello,
                    credential: credential,
                    transcript: transcript
                )
                guard case .authenticationProof = try await receive(io: io, crypto: sessionCrypto) else { return }
                let catalogRequest = try await receive(io: io, crypto: sessionCrypto)
                await messages.record(catalogRequest)
                guard catalogRequest == .catalogRequest else { return }
                if let catalogGate { await catalogGate.wait() }
                try await io.send(.encrypted(try sessionCrypto.seal(.catalogSnapshot(revision: catalogRevision, controls: []))))
                let commit = try await receive(io: io, crypto: sessionCrypto)
                await messages.record(commit)
                guard commit == .pairingCommit(.init(transactionID: transactionID)) else { return }
                if dropCommitReply {
                    await io.cancel()
                    guard let recoveryConnection = await iterator.next() else { return }
                    let recoveryIO = RemoteConnectionIO(connection: recoveryConnection)
                    try await recoveryIO.start()
                    guard case let .clientHello(recoveryHello)? = (try await recoveryIO.receive()).plaintext else { return }
                    let recoveryKey = P256.KeyAgreement.PrivateKey()
                    let recoveryServerHello = ServerHello(
                        version: .current,
                        macID: macID,
                        macName: "Studio",
                        ephemeralPublicKey: recoveryKey.publicKey.rawRepresentation,
                        challenge: Data(repeating: 8, count: 32)
                    )
                    try await recoveryIO.send(.plaintext(.serverHello(recoveryServerHello)))
                    let recoveryTranscript = try RemoteHandshakeCrypto.transcript(
                        client: recoveryHello,
                        server: recoveryServerHello
                    )
                    let recoveryCrypto = try makeCrypto(
                        key: recoveryKey,
                        hello: recoveryHello,
                        credential: credential,
                        transcript: recoveryTranscript
                    )
                    guard case .authenticationProof = try await receive(io: recoveryIO, crypto: recoveryCrypto) else { return }
                    try await recoveryIO.send(.encrypted(try recoveryCrypto.seal(.authenticationResult(.success(.init(
                        sessionID: UUID(),
                        catalogRevision: catalogRevision
                    ))))))
                    let status = try await receive(io: recoveryIO, crypto: recoveryCrypto)
                    await messages.record(status)
                    guard status == .pairingStatusRequest(.init(transactionID: transactionID)) else { return }
                    try await recoveryIO.send(.encrypted(try recoveryCrypto.seal(.pairingStatus(.init(
                        transactionID: transactionID,
                        state: .committed
                    )))))
                    _ = try? await recoveryIO.receive()
                    await recoveryIO.cancel()
                    return
                }
                try await io.send(.encrypted(try sessionCrypto.seal(.pairingCommitted(.init(transactionID: transactionID)))))
                if sendRevocationAfterCatalog {
                    try await io.send(.encrypted(try sessionCrypto.seal(.credentialRevoked)))
                    _ = try? await io.receive()
                } else if stayConnected {
                    while Task.isCancelled == false {
                        let message = try await receive(io: io, crypto: sessionCrypto)
                        await messages.record(message)
                        if message == .brightnessSubscriptionUpdate(true), let brightnessSnapshotOnSubscribe {
                            try await io.send(.encrypted(try sessionCrypto.seal(.brightnessSnapshot(brightnessSnapshotOnSubscribe))))
                        }
                        if message == .menuBarSpacingSubscriptionUpdate(true), let menuBarSpacingSnapshotOnSubscribe {
                            try await io.send(.encrypted(try sessionCrypto.seal(.menuBarSpacingSnapshot(menuBarSpacingSnapshotOnSubscribe))))
                        }
                        if case let .homeAssistantSubscriptionUpdate(subscription) = message, let homeAssistantEntitiesOnSubscribe {
                            try await io.send(.encrypted(try sessionCrypto.seal(.homeAssistantSnapshot(.init(
                                subscriptionID: subscription.id, status: .connected, entities: homeAssistantEntitiesOnSubscribe
                            )))))
                        }
                        if case let .homeAssistantCommand(command) = message {
                            try await io.send(.encrypted(try sessionCrypto.seal(.homeAssistantCommandResult(.init(
                                requestID: command.requestID, failure: .rejected
                            )))))
                        }
                        if case let .skywalkVoice(voice) = message, voice.content == .begin, let skywalkStateOnBegin {
                            try await io.send(.encrypted(try sessionCrypto.seal(.skywalkVoiceStatus(.init(
                                utteranceID: voice.utteranceID, state: skywalkStateOnBegin
                            )))))
                        }
                        if message == .screenshotsSubscriptionUpdate(true), let screenshotsLibraryOnSubscribe {
                            try await io.send(.encrypted(try sessionCrypto.seal(.screenshotsLibrary(screenshotsLibraryOnSubscribe))))
                        }
                        if case let .screenshotImageRequest(request) = message, let screenshotImageData {
                            if let screenshotImageGate { await screenshotImageGate.wait() }
                            for reply in try RemoteScreenshotImageEncoder.messages(
                                request: request,
                                contentType: "public.png",
                                data: screenshotImageData
                            ) {
                                try await io.send(.encrypted(try sessionCrypto.seal(reply)))
                            }
                        }
                    }
                } else if awaitOneMessageAfterCommit {
                    // A `.current` session asks for the Aphrodite library right after the commit
                    // (`requestAphroditeLibraryIfSupported`); wait past it for the test's own message.
                    while let message = try? await receive(io: io, crypto: sessionCrypto),
                          message == .aphroditeLibraryRequest {}
                }
                await io.cancel()
            } catch {
                // Connection teardown is expected in cancellation-path tests.
            }
        }
        return PairingLoopbackServer(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            listener: listener,
            task: task,
            messages: messages,
            connections: connectionRegistry
        )
    }

    var receivedMessages: [RemoteMessage] { get async { await messages.values } }

    func waitUntilFinished() async { await task.value }

    func stopAdvertising() { listener.cancel() }

    func cancel() {
        task.cancel()
        listener.cancel()
        connections.cancelAll()
    }

    fileprivate static func startListener(_ listener: NWListener) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let gate = ListenerStartContinuation(continuation)
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: gate.resume()
                case let .failed(error): gate.resume(throwing: error)
                case .cancelled: gate.resume(throwing: CancellationError())
                default: break
                }
            }
            listener.start(queue: .global(qos: .userInitiated))
        }
    }

    fileprivate static func makeCrypto(
        key: P256.KeyAgreement.PrivateKey,
        hello: ClientHello,
        credential: Data,
        transcript: Data
    ) throws -> RemoteSessionCrypto {
        let keys = try RemoteSessionCrypto.deriveSessionKeys(
            role: .server,
            privateKey: key,
            peerPublicKey: hello.ephemeralPublicKey,
            credential: credential,
            transcript: transcript
        )
        return RemoteSessionCrypto(sendKey: keys.send, receiveKey: keys.receive, noncePrefix: 991)
    }

    fileprivate static func receive(io: RemoteConnectionIO, crypto: RemoteSessionCrypto) async throws -> RemoteMessage {
        let packet = try await io.receive()
        guard let encrypted = packet.encrypted else { throw TestProtocolError.unexpectedMessage }
        return try crypto.open(encrypted)
    }
}

private actor PairingMessageRecorder {
    private(set) var values: [RemoteMessage] = []
    func record(_ message: RemoteMessage) { values.append(message) }
}

private final class PairingConnectionRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [NWConnection] = []

    func add(_ connection: NWConnection) { lock.withLock { values.append(connection) } }
    func cancelAll() {
        let connections = lock.withLock { values }
        connections.forEach { $0.cancel() }
    }
}

private actor RemoteConnectionEventRecorder {
    private(set) var values: [RemoteConnectionEvent] = []
    private var authenticationWaiters: [UUID: [CheckedContinuation<Void, Never>]] = [:]
    private var persistenceRestoreWaiters: [CheckedContinuation<Void, Never>] = []

    func record(_ event: RemoteConnectionEvent) {
        values.append(event)
        if case .persistenceRestored = event {
            let waiters = persistenceRestoreWaiters
            persistenceRestoreWaiters.removeAll()
            waiters.forEach { $0.resume() }
        }
        guard case let .authenticated(id) = event else { return }
        let waiters = authenticationWaiters.removeValue(forKey: id) ?? []
        waiters.forEach { $0.resume() }
    }

    func waitUntilPersistenceRestored() async {
        guard values.contains(.persistenceRestored) == false else { return }
        await withCheckedContinuation { persistenceRestoreWaiters.append($0) }
    }

    func waitUntilAuthenticated(_ id: UUID) async {
        guard values.contains(where: {
            if case let .authenticated(value) = $0 { return value == id }
            return false
        }) == false else { return }
        await withCheckedContinuation { authenticationWaiters[id, default: []].append($0) }
    }
}

private final class PairingRecoveryLoopbackServer: @unchecked Sendable {
    enum Resolution: Sendable { case abort, commit }

    let endpoint: NWEndpoint
    private let listener: NWListener
    private let task: Task<Void, Never>
    private let messages: PairingMessageRecorder
    private let resolved: OperationGate
    private let connections: PairingConnectionRegistry

    private init(
        endpoint: NWEndpoint,
        listener: NWListener,
        task: Task<Void, Never>,
        messages: PairingMessageRecorder,
        resolved: OperationGate,
        connections: PairingConnectionRegistry
    ) {
        self.endpoint = endpoint
        self.listener = listener
        self.task = task
        self.messages = messages
        self.resolved = resolved
        self.connections = connections
    }

    static func start(
        macID: UUID,
        transactionID: UUID,
        credential: Data,
        expectedResolution: Resolution
    ) async throws -> Self {
        let listener = try NWListener(using: .tcp, on: .any)
        let connectionRegistry = PairingConnectionRegistry()
        let messageRecorder = PairingMessageRecorder()
        let resolved = OperationGate()
        let connection = OneShotConnectionContinuation()
        listener.newConnectionHandler = {
            connectionRegistry.add($0)
            connection.resume($0)
        }
        try await PairingLoopbackServer.startListener(listener)
        let port = try #require(listener.port)
        let task = Task {
            do {
                let connection = try await connection.value()
                let io = RemoteConnectionIO(connection: connection)
                try await io.start()
                guard case let .clientHello(hello)? = (try await io.receive()).plaintext else { return }
                let key = P256.KeyAgreement.PrivateKey()
                let serverHello = ServerHello(
                    version: .current,
                    macID: macID,
                    macName: "Studio",
                    ephemeralPublicKey: key.publicKey.rawRepresentation,
                    challenge: Data(repeating: 9, count: 32)
                )
                try await io.send(.plaintext(.serverHello(serverHello)))
                let transcript = try RemoteHandshakeCrypto.transcript(client: hello, server: serverHello)
                let crypto = try PairingLoopbackServer.makeCrypto(
                    key: key,
                    hello: hello,
                    credential: credential,
                    transcript: transcript
                )
                guard case .authenticationProof = try await PairingLoopbackServer.receive(io: io, crypto: crypto) else {
                    return
                }
                try await io.send(.encrypted(try crypto.seal(.authenticationResult(.success(.init(
                    sessionID: UUID(),
                    catalogRevision: 1
                ))))))

                switch expectedResolution {
                case .abort:
                    let abort = try await PairingLoopbackServer.receive(io: io, crypto: crypto)
                    await messageRecorder.record(abort)
                    guard abort == .pairingAbort(.init(transactionID: transactionID)) else { return }
                    await resolved.open()
                case .commit:
                    let status = try await PairingLoopbackServer.receive(io: io, crypto: crypto)
                    await messageRecorder.record(status)
                    guard status == .pairingStatusRequest(.init(transactionID: transactionID)) else { return }
                    try await io.send(.encrypted(try crypto.seal(.pairingStatus(.init(
                        transactionID: transactionID,
                        state: .prepared
                    )))))
                    let commit = try await PairingLoopbackServer.receive(io: io, crypto: crypto)
                    await messageRecorder.record(commit)
                    guard commit == .pairingCommit(.init(transactionID: transactionID)) else { return }
                    try await io.send(.encrypted(try crypto.seal(.pairingCommitted(.init(transactionID: transactionID)))))
                    let catalog = try await PairingLoopbackServer.receive(io: io, crypto: crypto)
                    await messageRecorder.record(catalog)
                    guard catalog == .catalogRequest else { return }
                    try await io.send(.encrypted(try crypto.seal(.catalogSnapshot(revision: 1, controls: []))))
                    await resolved.open()
                    while Task.isCancelled == false { _ = try await io.receive() }
                }
                await io.cancel()
            } catch {
                // Test teardown and expected client cancellation close the transport.
            }
        }
        return Self(
            endpoint: .hostPort(host: .ipv4(.loopback), port: port),
            listener: listener,
            task: task,
            messages: messageRecorder,
            resolved: resolved,
            connections: connectionRegistry
        )
    }

    var receivedMessages: [RemoteMessage] { get async { await messages.values } }
    func waitUntilResolved() async { await resolved.wait() }
    func cancel() {
        task.cancel()
        listener.cancel()
        connections.cancelAll()
    }
}

private final class OneShotConnectionContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var connection: NWConnection?
    private var continuation: CheckedContinuation<NWConnection, Swift.Error>?

    func resume(_ connection: NWConnection) {
        let continuation = lock.withLock { () -> CheckedContinuation<NWConnection, Swift.Error>? in
            guard self.connection == nil else { return nil }
            self.connection = connection
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(returning: connection)
    }

    func value() async throws -> NWConnection {
        if let connection = lock.withLock({ connection }) { return connection }
        return try await withCheckedThrowingContinuation { continuation in
            let existing = lock.withLock { () -> NWConnection? in
                if let connection { return connection }
                self.continuation = continuation
                return nil
            }
            if let existing { continuation.resume(returning: existing) }
        }
    }
}

private actor CatalogPreflightGate {
    private var callCount = 0
    private var isOpen = false
    private var candidateWaiters: [CheckedContinuation<Void, Never>] = []
    private var enteredWaiters: [CheckedContinuation<Void, Never>] = []
    private var candidateEntered = false

    func waitIfCandidate() async {
        callCount += 1
        guard callCount > 1, isOpen == false else { return }
        candidateEntered = true
        let entered = enteredWaiters
        enteredWaiters.removeAll()
        entered.forEach { $0.resume() }
        await withCheckedContinuation { candidateWaiters.append($0) }
    }

    func waitUntilCandidateEntered() async {
        guard candidateEntered == false else { return }
        await withCheckedContinuation { enteredWaiters.append($0) }
    }

    func open() {
        isOpen = true
        let waiters = candidateWaiters
        candidateWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

private actor SecondHookGate {
    private var count = 0
    private var isOpen = false
    private var entered = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []
    private var enteredWaiters: [CheckedContinuation<Void, Never>] = []

    func waitIfSecond() async {
        count += 1
        guard count > 1, isOpen == false else { return }
        entered = true
        let observers = enteredWaiters
        enteredWaiters.removeAll()
        observers.forEach { $0.resume() }
        await withCheckedContinuation { operationWaiters.append($0) }
    }

    func waitUntilSecondEntered() async {
        guard entered == false else { return }
        await withCheckedContinuation { enteredWaiters.append($0) }
    }

    func open() {
        isOpen = true
        let waiters = operationWaiters
        operationWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

private actor GatedCredentialStore {
    private let gate: OperationGate
    private var credentials: [UUID: Data] = [:]

    init(gate: OperationGate) { self.gate = gate }

    nonisolated var client: RemoteKeychainClient {
        RemoteKeychainClient(
            saveCredential: { [weak self] id, credential in
                guard let self else { throw CancellationError() }
                await self.save(id, credential: credential)
            },
            loadCredential: { [weak self] id in await self?.load(id) },
            deleteCredential: { [weak self] id in await self?.delete(id) },
            deleteCredentialIfMatches: { [weak self] id, expected in
                await self?.delete(id, matching: expected) ?? false
            }
        )
    }

    func load(_ id: UUID) -> Data? { credentials[id] }

    private func save(_ id: UUID, credential: Data) async {
        await gate.wait()
        credentials[id] = credential
    }

    private func delete(_ id: UUID) { credentials[id] = nil }

    private func delete(_ id: UUID, matching expected: Data) -> Bool {
        guard credentials[id] == expected else { return false }
        credentials[id] = nil
        return true
    }
}

private actor SessionCloseRecorder {
    private(set) var count = 0
    func record() { count += 1 }
}

private actor FailOncePairingRestore {
    enum Failure: Swift.Error { case injected }

    private let backing: RemotePersistenceClient
    private var failed = false

    init(backing: RemotePersistenceClient) { self.backing = backing }

    func call(_ record: PreparedPairingPersistenceRecord) async throws {
        if failed == false {
            failed = true
            throw Failure.injected
        }
        try await backing.restorePairingState(record)
    }
}

private actor ControllablePairingRestore {
    enum Failure: Swift.Error { case injected }

    private let backing: RemotePersistenceClient
    private var isAllowed = false

    init(backing: RemotePersistenceClient) { self.backing = backing }

    func call(_ record: PreparedPairingPersistenceRecord) async throws {
        guard isAllowed else { throw Failure.injected }
        try await backing.restorePairingState(record)
    }

    func allowRestoration() { isAllowed = true }
}

private actor RuntimeSelectionRecorder {
    private(set) var ids: [UUID?] = []
    func record(_ id: UUID?) { ids.append(id) }
}

private actor ReconnectStartRecorder {
    private(set) var count = 0
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []

    func record() {
        count += 1
        let ready = waiters.filter { count >= $0.0 }
        waiters.removeAll { count >= $0.0 }
        ready.forEach { $0.1.resume() }
    }

    func waitUntilCount(_ expected: Int) async {
        guard count < expected else { return }
        await withCheckedContinuation { waiters.append((expected, $0)) }
    }
}

private actor ScreenshotCacheRemovalRecorder {
    private(set) var values: [UUID] = []
    func record(_ value: UUID) { values.append(value) }
}

private actor ForgetOperationRecorder {
    enum Value: Equatable, Sendable { case close, deleteCredential }
    private(set) var values: [Value] = []
    func record(_ value: Value) { values.append(value) }
}

private actor OrderedCredentialStore {
    private var credentials: [UUID: Data] = [:]
    private let recorder: ForgetOperationRecorder

    init(recorder: ForgetOperationRecorder) {
        self.recorder = recorder
    }

    nonisolated var client: RemoteKeychainClient {
        RemoteKeychainClient(
            saveCredential: { [weak self] id, credential in
                await self?.save(id, credential: credential)
            },
            loadCredential: { [weak self] id in await self?.load(id) },
            deleteCredential: { [weak self] id in await self?.delete(id) },
            deleteCredentialIfMatches: { [weak self] id, expected in
                await self?.delete(id, matching: expected) ?? false
            }
        )
    }

    private func save(_ id: UUID, credential: Data) {
        credentials[id] = credential
    }

    private func load(_ id: UUID) -> Data? {
        credentials[id]
    }

    private func delete(_ id: UUID) async {
        await recorder.record(.deleteCredential)
        credentials[id] = nil
    }

    private func delete(_ id: UUID, matching expected: Data) async -> Bool {
        guard credentials[id] == expected else { return false }
        await recorder.record(.deleteCredential)
        credentials[id] = nil
        return true
    }
}

private actor MutationGatedCredentialStore {
    private var credentials: [UUID: Data]
    private let saveGate: OperationGate
    private let deleteGate: OperationGate
    private(set) var conditionalDeleteAttempts = 0

    init(initial: [UUID: Data], saveGate: OperationGate, deleteGate: OperationGate) {
        credentials = initial
        self.saveGate = saveGate
        self.deleteGate = deleteGate
    }

    nonisolated var client: RemoteKeychainClient {
        RemoteKeychainClient(
            saveCredential: { [weak self] id, credential in
                try await self?.save(id, credential: credential)
            },
            loadCredential: { [weak self] id in await self?.load(id) },
            deleteCredential: { [weak self] id in await self?.delete(id) },
            deleteCredentialIfMatches: { [weak self] id, expected in
                await self?.delete(id, matching: expected) ?? false
            }
        )
    }

    func load(_ id: UUID) -> Data? { credentials[id] }

    private func save(_ id: UUID, credential: Data) async throws {
        await saveGate.wait()
        credentials[id] = credential
    }

    private func delete(_ id: UUID) { credentials[id] = nil }

    private func delete(_ id: UUID, matching expected: Data) async -> Bool {
        conditionalDeleteAttempts += 1
        await deleteGate.wait()
        guard credentials[id] == expected else { return false }
        credentials[id] = nil
        return true
    }
}

private actor ObservedCredentialStore {
    private var credentials: [UUID: Data] = [:]
    private var deleteWaiters: [CheckedContinuation<Void, Never>] = []
    private var deleteAttempted = false

    nonisolated var client: RemoteKeychainClient {
        RemoteKeychainClient(
            saveCredential: { [weak self] id, value in await self?.save(id, value: value) },
            loadCredential: { [weak self] id in await self?.load(id) },
            deleteCredential: { [weak self] id in await self?.delete(id) },
            deleteCredentialIfMatches: { [weak self] id, expected in
                await self?.delete(id, matching: expected) ?? false
            }
        )
    }

    func load(_ id: UUID) -> Data? { credentials[id] }

    func waitForConditionalDelete() async {
        guard deleteAttempted == false else { return }
        await withCheckedContinuation { deleteWaiters.append($0) }
    }

    private func save(_ id: UUID, value: Data) { credentials[id] = value }
    private func delete(_ id: UUID) { credentials[id] = nil }

    private func delete(_ id: UUID, matching expected: Data) -> Bool {
        deleteAttempted = true
        let waiters = deleteWaiters
        deleteWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
        guard credentials[id] == expected else { return false }
        credentials[id] = nil
        return true
    }
}

private extension RemoteAppFeature.State {
    /// The System Monitor, Sound Mixer, Brightness, Menu Bar Spacing and Home Assistant state `syncSettingsState` keeps in step with
    /// the selected Mac; a newly selected Mac starts on the default monitor layout.
    mutating func syncSelectedMacChildren(_ id: UUID, _ connectionState: DashboardFeature.ConnectionState) {
        if systemMonitor.selectedMacID != id { systemMonitor.layout = .default(macID: id) }
        systemMonitor.selectedMacID = id
        systemMonitor.connectionState = connectionState
        soundMixer.selectedMacID = id
        soundMixer.connectionState = connectionState
        brightness.selectedMacID = id
        brightness.connectionState = connectionState
        menuBarSpacing.selectedMacID = id
        menuBarSpacing.connectionState = connectionState
        homeAssistant.selectedMacID = id
        homeAssistant.connectionState = connectionState
        trackpad.selectedMacID = id
        trackpad.connectionState = connectionState
    }
}
