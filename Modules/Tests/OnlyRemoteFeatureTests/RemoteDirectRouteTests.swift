import ComposableArchitecture
import Foundation
import Network
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteDirectRouteTests {
    @Test func reconnectPrefersFreshLocalRoutesEvenAfterTailscaleWasLastSuccessful() throws {
        let address = try RemoteDirectEndpoint(host: "100.80.20.1", port: 41987)
        let direct = NWEndpoint.hostPort(host: .init(address.host), port: 41987)
        var mac = PairedMac(id: UUID(), displayName: "Studio", requiresPairing: false)
        mac.tailscaleEndpoint = address
        mac.lastEndpointDescription = String(describing: direct)

        let remoteOnly = RemoteConnectionRuntime.routes(for: mac, discovered: [])
        #expect(remoteOnly.map(\.id) == [mac.id])
        #expect(remoteOnly.map(\.endpoint) == [direct])

        let local = DiscoveredMac(
            id: mac.id, displayName: mac.displayName,
            endpoint: .service(name: "Studio", type: "_onlyswitch._tcp", domain: "local.", interface: nil),
            protocolVersion: .current
        )
        let other = DiscoveredMac(
            id: UUID(), displayName: mac.displayName,
            endpoint: .hostPort(host: "192.168.1.40", port: 41987), protocolVersion: .current
        )
        let routes = RemoteConnectionRuntime.routes(for: mac, discovered: [other, local] + remoteOnly)
        #expect(routes.map(\.id) == [mac.id, mac.id])
        #expect(routes.map(\.endpoint) == [local.endpoint, direct])
    }

    @Test func pairingTriesBonjourThenUniqueLANThenTailscale() async throws {
        let lan = try RemoteDirectEndpoint(host: "192.168.1.40", port: 47831)
        let tailscale = try RemoteDirectEndpoint(host: "100.80.20.1", port: 47831)
        let local = DiscoveredMac(
            id: UUID(), displayName: "Studio",
            endpoint: .service(name: "Studio", type: "_onlyswitch._tcp", domain: "local.", interface: nil),
            protocolVersion: .current
        )
        let lanAddress = try #require(lan.networkEndpoint)
        let fallback = try #require(tailscale.networkEndpoint)
        let target = DiscoveredMac(
            id: local.id, displayName: local.displayName, endpoint: lanAddress, protocolVersion: .current,
            lanEndpoint: lan, tailscaleEndpoint: tailscale
        )
        let routes = RemoteConnectionRuntime.pairingRoutes(for: target, discovered: [local])
        #expect(routes == [local.endpoint, lanAddress, fallback])
        let attempted = LockIsolated<[NWEndpoint]>([])
        let (connected, _) = try await RemoteConnectionRuntime.firstReachable(routes) { route in
            attempted.withValue { $0.append(route) }
            guard route == fallback else { throw NWError.posix(.ENETUNREACH) }
        }
        #expect(connected == fallback)
        #expect(attempted.value == routes)
    }

    @Test func cancellationAndProtocolRejectionNeverTryAnotherRoute() async {
        let routes: [NWEndpoint] = [
            .hostPort(host: "192.168.1.40", port: 47831), .hostPort(host: "100.80.20.1", port: 47831)
        ]
        let terminal: [any Error] = [
            CancellationError(), RemoteClientSession.AuthenticatedCredentialRevocation(),
            RemoteProtocolError(code: .invalidFrame, message: "Invalid server hello"),
            RemoteProtocolError(code: .authenticationFailed, message: "Invalid pairing proof"),
            RemoteProtocolError(code: .pairingRateLimited, message: "Rate limited")
        ]
        for error in terminal {
            let attempted = LockIsolated<[NWEndpoint]>([])
            do {
                _ = try await RemoteConnectionRuntime.firstReachable(routes) { route -> Void in
                    attempted.withValue { $0.append(route) }
                    throw error
                }
                Issue.record("Expected a failed connection")
            } catch {
                #expect(attempted.value == [routes[0]])
            }
        }
    }

    @Test func onlyColdStartsWithFallbackWaitForLocalDiscovery() throws {
        var mac = PairedMac(id: UUID(), displayName: "Studio", requiresPairing: false)
        #expect(RemoteConnectionRuntime.discoveryGrace(for: mac, hasLocalRoute: false) == .zero)
        mac.tailscaleEndpoint = try RemoteDirectEndpoint(host: "100.80.20.1", port: 47831)
        #expect(RemoteConnectionRuntime.discoveryGrace(for: mac, hasLocalRoute: true) == .zero)
        #expect(RemoteConnectionRuntime.discoveryGrace(for: mac, hasLocalRoute: false) == .milliseconds(750))
    }

    @Test func legacyMacHasNoImplicitDirectRoute() throws {
        let legacy = """
        {"id":"\(UUID().uuidString)","displayName":"Studio","lastEndpointDescription":"100.80.20.1:47831","requiresPairing":false}
        """
        let mac = try JSONDecoder().decode(PairedMac.self, from: Data(legacy.utf8))
        #expect(mac.tailscaleEndpoint == nil)
        #expect(RemoteConnectionRuntime.routes(for: mac, discovered: []).isEmpty)
    }

    @Test func savedFallbackSurvivesLocalReconnectUntilMacIsForgotten() async throws {
        let store = RemotePersistenceClient.inMemory()
        var mac = PairedMac(id: UUID(), displayName: "Studio", requiresPairing: false)
        mac.tailscaleEndpoint = try RemoteDirectEndpoint(host: "studio.example.ts.net", port: 47831)
        let persisted = try JSONDecoder().decode(PairedMac.self, from: JSONEncoder().encode(mac))
        #expect(persisted == mac)
        try await store.upsertPairedMac(persisted)
        try await store.updateEndpoint(mac.id, "Studio.local", .distantPast)
        let saved = try #require(try await store.loadPairedMacs().first)
        #expect(saved.tailscaleEndpoint == mac.tailscaleEndpoint)
        try await store.forgetMac(mac.id)
        #expect(try await store.loadPairedMacs().isEmpty)
    }
}
