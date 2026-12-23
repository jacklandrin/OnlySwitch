import Darwin
import Dependencies
import Foundation
import RemoteCore
import Tailscale

struct RemotePairingAddressClient: Sendable {
    var addresses: @Sendable () async -> (lan: String?, tailscale: String?)
}

extension RemotePairingAddressClient: DependencyKey {
    static var liveValue: Self {
        @Dependency(\.tailscaleClient) var tailscale
        return live(lanAddress: activeLANAddress, tailscale: tailscale)
    }

    static let testValue = Self(addresses: { (nil, nil) })

    static func live(
        lanAddress: @escaping @Sendable () -> String?,
        tailscale: TailscaleClient
    ) -> Self {
        Self {
            let lan = lanAddress()
            let connection = try? await tailscale.snapshot().connection
            let candidate = connection?.status == .running ? connection?.primaryIPAddress : nil
            let endpoint = candidate.flatMap { try? RemoteDirectEndpoint(host: $0, port: RemotePairingInvitation.defaultPort) }
            // Invitations contain literal self-addresses only, never account or peer data.
            let vpn = endpoint?.isTailscale == true && endpoint?.host.hasSuffix(".ts.net") == false
                ? endpoint?.host : nil
            return (lan, vpn)
        }
    }

    private static func activeLANAddress() -> String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return nil }
        defer { freeifaddrs(interfaces) }
        var addresses: [(name: String, host: String)] = []
        var next: UnsafeMutablePointer<ifaddrs>? = first
        while let current = next {
            defer { next = current.pointee.ifa_next }
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0,
                  let address = interface.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) || address.pointee.sa_family == UInt8(AF_INET6) else { continue }
            let name = String(cString: interface.ifa_name)
            // Ignore virtual/tunnel and peer-to-peer interfaces, even if they carry a private IP.
            guard name.hasPrefix("en"), name.dropFirst(2).allSatisfy(\.isNumber) else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let host = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            guard let endpoint = try? RemoteDirectEndpoint(host: host, port: RemotePairingInvitation.defaultPort), endpoint.isLAN else { continue }
            addresses.append((name, endpoint.host))
        }
        return addresses.sorted { ($0.name, $0.host) < ($1.name, $1.host) }.first?.host
    }
}

extension DependencyValues {
    var remotePairingAddresses: RemotePairingAddressClient {
        get { self[RemotePairingAddressClient.self] }
        set { self[RemotePairingAddressClient.self] = newValue }
    }
}
