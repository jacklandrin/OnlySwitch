import Foundation
import Network
import RemoteCore
import RemoteTransport

extension RemoteDirectEndpoint {
    var networkEndpoint: NWEndpoint? {
        guard let port = NWEndpoint.Port(rawValue: port) else { return nil }
        return .hostPort(host: .init(host), port: port)
    }
}

extension RemoteConnectionRuntime {
    static func discoveryGrace(for mac: PairedMac, hasLocalRoute: Bool) -> Duration {
        mac.tailscaleEndpoint != nil && !hasLocalRoute ? .milliseconds(750) : .zero
    }

    static func routes(for mac: PairedMac, discovered: [DiscoveredMac]) -> [DiscoveredMac] {
        let local = orderedCandidates(
            discovered.filter { $0.id == mac.id },
            preferredEndpointDescription: mac.lastEndpointDescription
        )
        guard let fallback = mac.tailscaleEndpoint, fallback.isTailscale,
              let endpoint = fallback.networkEndpoint else { return local }
        return local.filter { $0.endpoint != endpoint } + [
            DiscoveredMac(id: mac.id, displayName: mac.displayName, endpoint: endpoint, protocolVersion: .current)
        ]
    }

    static func pairingRoutes(for mac: DiscoveredMac, discovered: [DiscoveredMac]) -> [NWEndpoint] {
        guard mac.lanEndpoint != nil || mac.tailscaleEndpoint != nil else { return [mac.endpoint] }
        let fallback = mac.tailscaleEndpoint?.networkEndpoint
        let local = orderedCandidates(discovered.filter { $0.id == mac.id && $0.endpoint != fallback })
        var routes = local.map(\.endpoint)
        for endpoint in [mac.endpoint, mac.lanEndpoint?.networkEndpoint].compactMap({ $0 })
            where endpoint != fallback && !routes.contains(endpoint) {
            routes.append(endpoint)
        }
        if let fallback { routes.append(fallback) }
        return routes
    }

    static func canTryNextRoute(after error: any Error) -> Bool {
        switch error {
        case is NWError, RemoteConnectionIO.ConnectionError.closed: true
        case let error as RemoteProtocolError: error.code == .requestTimedOut
        default: false
        }
    }

    /// Probe the identity-checked hello before sending a pairing proof on exactly one connection.
    static func firstReachable<Value: Sendable>(
        _ endpoints: [NWEndpoint],
        connect: @escaping @Sendable (NWEndpoint) async throws -> Value
    ) async throws -> (NWEndpoint, Value) {
        for (index, endpoint) in endpoints.enumerated() {
            try Task.checkCancellation()
            let hasFallback = index + 1 < endpoints.count
            do {
                let value = try await withTimeout(hasFallback ? .seconds(3) : .seconds(15)) {
                    try await connect(endpoint)
                }
                return (endpoint, value)
            } catch {
                try Task.checkCancellation()
                guard hasFallback, canTryNextRoute(after: error) else { throw error }
            }
        }
        throw RemoteProtocolError(code: .requestTimedOut, message: "No reachable Mac candidate")
    }
}
