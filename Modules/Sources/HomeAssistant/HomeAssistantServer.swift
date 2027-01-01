import Darwin
import Foundation

public enum HomeAssistantAddressError: Error, Equatable, Sendable {
    case empty
    /// Only `http` and `https` are accepted.
    case unsupportedScheme
    /// A user name or password in the address is refused instead of being dropped silently.
    case userInfoNotAllowed
    case invalid
}

/// The address of one Home Assistant server, reduced to its origin.
public struct HomeAssistantServer: Equatable, Sendable {
    /// Scheme, host and port: lowercase, without the scheme's default port and without a trailing slash.
    /// The token is stored under this text, so equal servers must give equal origins.
    public let origin: String

    /// `/api/websocket` on the same host and port; `ws` for `http`, `wss` for `https`.
    public let webSocketURL: URL
    public let isEncrypted: Bool
    /// Lowercase, IPv6 addresses without brackets.
    private let host: String

    /// Whether the host is on this Mac, in the local network or in a private overlay network.
    /// Decided from the text alone; names are never resolved.
    public var isLocal: Bool {
        if let bytes = Self.addressBytes(host, family: AF_INET6) {
            return Self.isLocalIPv6(bytes)
        }
        if let bytes = Self.addressBytes(host, family: AF_INET) {
            return Self.isLocalIPv4(bytes)
        }
        // The resolver also reads numbers such as `3405803781` or `0xcb007105` as IPv4 addresses.
        // They have no dot, but they are not local names.
        var address = in_addr()
        if inet_aton(host, &address) != 0 { return false }
        let name = host.hasSuffix(".") ? String(host.dropLast()) : host
        return !name.contains(".") || [".local", ".home.arpa", ".ts.net"].contains { name.hasSuffix($0) }
    }

    /// The server of a stored origin. `nil` if nothing usable is stored: the value also comes from imported
    /// backups, so it is parsed like an entry. Every place that asks whether a server is set up uses this.
    public static func stored(_ origin: String?) -> Self? {
        origin.flatMap { try? parse($0) }
    }

    /// Accepts what a user types or pastes. A missing scheme means `http`; a missing port stays the
    /// default port of the scheme, never 8123. Path, query and fragment are dropped.
    public static func parse(_ input: String) throws(HomeAssistantAddressError) -> Self {
        var rest = Substring(input.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !rest.isEmpty else { throw .empty }

        var scheme = "http"
        if let match = rest.prefixMatch(of: /([A-Za-z][A-Za-z0-9+.\-]*):\/\//) {
            scheme = match.1.lowercased()
            rest = rest[match.range.upperBound...]
        }
        guard scheme == "http" || scheme == "https" else { throw .unsupportedScheme }

        let authority = rest.prefix { !"/?#".contains($0) }
        guard !authority.contains("@") else { throw .userInfoNotAllowed }
        let (host, port) = try split(authority)

        var origin = scheme + "://" + (host.contains(":") ? "[\(host)]" : host)
        let isEncrypted = scheme == "https"
        if let port, port != (isEncrypted ? 443 : 80) {
            origin += ":\(port)"
        }
        let socketScheme = isEncrypted ? "wss" : "ws"
        guard let url = URL(string: socketScheme + origin.dropFirst(scheme.count) + "/api/websocket") else {
            throw .invalid
        }
        return Self(origin: origin, webSocketURL: url, isEncrypted: isEncrypted, host: host)
    }

    /// Splits `host`, `host:port` and `[ipv6]:port`.
    private static func split(_ authority: Substring) throws(HomeAssistantAddressError) -> (String, Int?) {
        let host: String
        var portText: Substring?
        if authority.hasPrefix("[") {
            guard let end = authority.firstIndex(of: "]") else { throw .invalid }
            host = authority[authority.index(after: authority.startIndex)..<end].lowercased()
            let tail = authority[authority.index(after: end)...]
            if !tail.isEmpty {
                guard tail.hasPrefix(":") else { throw .invalid }
                portText = tail.dropFirst()
            }
            guard addressBytes(host, family: AF_INET6) != nil else { throw .invalid }
        } else {
            let parts = authority.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count <= 2, let first = parts.first else { throw .invalid }
            host = first.lowercased()
            if parts.count == 2 { portText = parts[1] }
            guard !host.isEmpty, host.allSatisfy({ $0.isLetter || $0.isNumber || "-._".contains($0) }) else {
                throw .invalid
            }
        }
        guard let portText else { return (host, nil) }
        guard let port = Int(portText), (1...65_535).contains(port) else { throw .invalid }
        return (host, port)
    }

    private static func addressBytes(_ text: String, family: Int32) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: family == AF_INET ? 4 : 16)
        return inet_pton(family, text, &bytes) == 1 ? bytes : nil
    }

    private static func isLocalIPv4(_ bytes: [UInt8]) -> Bool {
        switch (bytes[0], bytes[1]) {
        case (127, _), (10, _), (172, 16...31), (192, 168), (169, 254), (100, 64...127): true
        default: false
        }
    }

    private static func isLocalIPv6(_ bytes: [UInt8]) -> Bool {
        let isLoopback = bytes.dropLast().allSatisfy { $0 == 0 } && bytes[15] == 1
        let isUniqueLocal = bytes[0] & 0xFE == 0xFC
        let isLinkLocal = bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80
        return isLoopback || isUniqueLocal || isLinkLocal
    }
}
