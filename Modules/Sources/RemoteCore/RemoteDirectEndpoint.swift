import Darwin
import Foundation

/// A route hint, never a substitute for authenticating the Mac.
public struct RemoteDirectEndpoint: Codable, Equatable, Sendable {
    public let host: String
    public let port: UInt16

    public var isLAN: Bool { Self.kind(host) == .lan }
    public var isTailscale: Bool { Self.kind(host) == .tailscale }

    public init(host: String, port: UInt16) throws {
        guard port != 0, Self.kind(host) != nil else { throw RemotePairingInvitation.Failure.invalid }
        self.host = host.lowercased()
        self.port = port
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(host: values.decode(String.self, forKey: .host), port: values.decode(UInt16.self, forKey: .port))
    }

    private enum Kind { case lan, tailscale }

    private static func kind(_ host: String) -> Kind? {
        guard (1...253).contains(host.utf8.count),
              host.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }

        var ipv4 = in_addr()
        if inet_pton(AF_INET, host, &ipv4) == 1 {
            // Darwin accepts padded octets that other resolvers can interpret as octal.
            guard host.split(separator: ".").allSatisfy({ $0.count == 1 || $0.first != "0" }) else { return nil }
            let ip = UInt32(bigEndian: ipv4.s_addr)
            switch ip {
            case 0x64400000...0x647FFFFF: return .tailscale
            case 0x0A000000...0x0AFFFFFF, 0xAC100000...0xAC1FFFFF, 0xC0A80000...0xC0A8FFFF: return .lan
            default: return nil
            }
        }
        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, host, &ipv6) == 1 {
            return withUnsafeBytes(of: ipv6) { bytes in
                if bytes.starts(with: [0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0]) { return .tailscale }
                return bytes[0] & 0xfe == 0xfc ? .lan : nil
            }
        }

        let name = host.lowercased()
        guard name.hasSuffix(".ts.net"),
              name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                  (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                      && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
              }) else { return nil }
        return .tailscale
    }
}
