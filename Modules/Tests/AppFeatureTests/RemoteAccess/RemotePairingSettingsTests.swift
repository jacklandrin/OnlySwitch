import ComposableArchitecture
import CoreImage
import Foundation
import RemoteCore
import Tailscale
import Testing
@testable import AppFeature

@MainActor
struct RemotePairingSettingsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let macID = UUID(uuidString: "00000000-0000-0000-0000-000000000123")!

    @Test
    func renderedQRCodeRoundTripsUnicodeInvitation() throws {
        let invitation = RemotePairingInvitation(
            macID: macID, displayName: "书房的 Mac", protocolVersion: .current,
            code: "23456789ABCD", expiresAt: now.addingTimeInterval(300),
            lan: try RemoteDirectEndpoint(host: "192.168.1.12", port: 47831),
            tailscale: try RemoteDirectEndpoint(host: "100.80.20.1", port: 47831)
        )
        let image = try #require(RemotePairingQRCode.render(try invitation.encoded()))
        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode, context: CIContext(),
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        let codes = detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        let text = try #require(codes.first)
        #expect(codes.count == 1)
        #expect(try RemotePairingInvitation.decode(text, now: now) == invitation)
    }

    @Test
    func productionUsesStablePortAndTestsCanRequestEphemeralPort() {
        #expect(RemoteHostConfiguration(displayName: "Mac").port == RemotePairingInvitation.defaultPort)
        #expect(RemoteHostConfiguration(displayName: "Test", port: 0).port == 0)
    }

    @Test
    func activePairingBuildsInvitationUsingActualHostIdentityAndPort() async throws {
        let window = PairingWindow(code: "23456789ABCD", expiresAt: now.addingTimeInterval(300))
        let invitation = RemotePairingInvitation(
            macID: macID, displayName: "Studio", protocolVersion: .current,
            code: window.code, expiresAt: window.expiresAt,
            lan: try RemoteDirectEndpoint(host: "192.168.1.12", port: 49777),
            tailscale: try RemoteDirectEndpoint(host: "100.80.20.1", port: 49777)
        )
        var state = RemoteAccessSettingsFeature.State(isEnabled: true, displayName: "Studio")
        state.hostStatus = .listening(port: 49777)
        let store = TestStore(initialState: state) { RemoteAccessSettingsFeature() } withDependencies: {
            $0.date.now = now
            $0.continuousClock = TestClock()
            $0.remotePairingAddresses = .init(addresses: { ("192.168.1.12", "100.80.20.1") })
            $0.remoteHost.pairingInvitation = { received, lan, tailscale in
                #expect(received == window)
                #expect(lan == "192.168.1.12")
                #expect(tailscale == "100.80.20.1")
                return invitation
            }
            $0.remoteHost.cancelPairing = {}
        }
        store.exhaustivity = .off
        await store.send(.pairingStarted(window))
        await store.receive(\.pairingInvitationResponse)
        #expect(store.state.pairingInvitation == invitation)
        await store.send(.cancelPairingTapped)
        await store.receive(\.pairingCancelled)
        #expect(store.state.pairingInvitation == nil)
        await store.finish()
    }

    @Test(arguments: ["cancel", "expiry", "replacement", "shutdown", "success"])
    func delayedInvitationCannotRestoreInvalidatedWindow(reason: String) async {
        let window = PairingWindow(code: "23456789ABCD", expiresAt: now.addingTimeInterval(300))
        let invitation = RemotePairingInvitation(
            macID: macID, displayName: "Studio", protocolVersion: .current,
            code: window.code, expiresAt: window.expiresAt, lan: nil, tailscale: nil
        )
        var state = RemoteAccessSettingsFeature.State(isEnabled: true, displayName: "Studio")
        state.hostStatus = .listening(port: 47831)
        state.pairingCode = window.code
        state.pairingExpiresAt = window.expiresAt
        state.pairingSecondsRemaining = 300
        state.pairingGeneration = 1
        state.pairingInvitation = invitation
        let store = TestStore(initialState: state) { RemoteAccessSettingsFeature() } withDependencies: {
            $0.date.now = now
            $0.continuousClock = TestClock()
            $0.remotePairingAddresses = .init(addresses: { (nil, nil) })
            $0.remoteHost.pairingInvitation = { _, _, _ in nil }
            $0.remoteHost.cancelPairing = {}
        }
        store.exhaustivity = .off
        switch reason {
        case "cancel": await store.send(.cancelPairingTapped)
        case "expiry": await store.send(.pairingTick(window.expiresAt))
        case "replacement":
            await store.send(.pairingStarted(.init(code: "ABCDEFGH2345", expiresAt: now.addingTimeInterval(200))))
        case "shutdown": await store.send(.hostEvent(.statusChanged(.stopped)))
        default: await store.send(.hostEvent(.pairingChanged(nil)))
        }
        await store.send(.pairingInvitationResponse(generation: 1, window: window, invitation: invitation))
        #expect(store.state.pairingInvitation == nil)
        if reason == "replacement" {
            await store.send(.cancelPairingTapped)
        }
        await store.finish()
    }

    @Test
    func cancellingWhileAddressLookupIsSuspendedDoesNotRequestInvitation() async {
        let window = PairingWindow(code: "23456789ABCD", expiresAt: now.addingTimeInterval(300))
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let (gate, gateContinuation) = AsyncStream.makeStream(of: Void.self)
        var state = RemoteAccessSettingsFeature.State(isEnabled: true)
        state.hostStatus = .listening(port: 47831)
        let store = TestStore(initialState: state) { RemoteAccessSettingsFeature() } withDependencies: {
            $0.date.now = now
            $0.continuousClock = TestClock()
            $0.remotePairingAddresses = .init(addresses: {
                startedContinuation.yield(())
                for await _ in gate { break }
                return ("192.168.1.12", "100.80.20.1")
            })
            $0.remoteHost.pairingInvitation = { _, _, _ in
                Issue.record("Cancelled address lookup must not publish an invitation")
                return nil
            }
            $0.remoteHost.cancelPairing = {}
        }
        store.exhaustivity = .off
        await store.send(.pairingStarted(window))
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
        startedContinuation.finish()
        await store.send(.hostEvent(.pairingChanged(window)))
        #expect(store.state.pairingGeneration == 1)
        await store.send(.cancelPairingTapped)
        gateContinuation.finish()
        await store.receive(\.pairingCancelled)
        await store.finish()
        #expect(store.state.pairingInvitation == nil)
    }

    @Test(arguments: [TailscaleConnection.Status.running, .stopped, .starting, .needsLogin])
    func addressSnapshotOnlyExportsConnectedLocalTailscaleIP(status: TailscaleConnection.Status) async {
        let client = RemotePairingAddressClient.live(
            lanAddress: { "192.168.1.12" },
            tailscale: .init(snapshot: {
                .init(accounts: [], connection: .init(status: status, primaryIPAddress: "100.80.20.1"))
            }, perform: { _ in Issue.record("Pairing must not mutate Tailscale") })
        )
        let addresses = await client.addresses()
        #expect(addresses.lan == "192.168.1.12")
        #expect(addresses.tailscale == (status == .running ? "100.80.20.1" : nil))
    }

    @Test
    func failedVPNReadPreservesLocalPairing() async {
        let client = RemotePairingAddressClient.live(
            lanAddress: { "192.168.1.12" },
            tailscale: .init(snapshot: { throw TailscaleError.unavailable }, perform: { _ in })
        )
        let addresses = await client.addresses()
        #expect(addresses.lan == "192.168.1.12")
        #expect(addresses.tailscale == nil)
    }
}
