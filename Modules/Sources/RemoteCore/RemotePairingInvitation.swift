import Foundation

/// A temporary, locally rendered invitation. Only its route may outlive pairing.
public struct RemotePairingInvitation: Equatable, Sendable {
    public static let defaultPort: UInt16 = 47831
    public enum Failure: Error { case invalid, expired }

    public let macID: UUID
    public let displayName: String
    public let protocolVersion: RemoteProtocolVersion
    public let code: String
    public let expiresAt: Date
    public let lan: RemoteDirectEndpoint?
    public let tailscale: RemoteDirectEndpoint?

    public init(macID: UUID, displayName: String, protocolVersion: RemoteProtocolVersion,
                code: String, expiresAt: Date, lan: RemoteDirectEndpoint?, tailscale: RemoteDirectEndpoint?) {
        self.macID = macID
        self.displayName = displayName
        self.protocolVersion = protocolVersion
        self.code = code
        self.expiresAt = expiresAt
        self.lan = lan
        self.tailscale = tailscale
    }

    private struct Payload: Codable {
        let format: String
        let macID: UUID
        let displayName: String
        let protocolVersion: RemoteProtocolVersion
        let code: String
        let expiresAt: Int64
        let lan: RemoteDirectEndpoint?
        let tailscale: RemoteDirectEndpoint?
    }

    private static let format = "onlyremote-pairing-v1"

    public func encoded() throws -> String {
        try validate()
        guard let seconds = Int64(exactly: expiresAt.timeIntervalSince1970.rounded(.down)) else {
            throw Failure.invalid
        }
        let payload = Payload(format: Self.format, macID: macID, displayName: displayName,
                              protocolVersion: protocolVersion, code: code, expiresAt: seconds,
                              lan: lan, tailscale: tailscale)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(payload)
        guard data.count <= 2048 else { throw Failure.invalid }
        return String(decoding: data, as: UTF8.self)
    }

    public static func decode(_ text: String, now: Date) throws -> Self {
        guard text.utf8.count <= 2048,
              let value = try? JSONDecoder().decode(Payload.self, from: Data(text.utf8)),
              value.format == format else { throw Failure.invalid }
        let invitation = Self(macID: value.macID, displayName: value.displayName,
                              protocolVersion: value.protocolVersion, code: value.code,
                              expiresAt: Date(timeIntervalSince1970: Double(value.expiresAt)),
                              lan: value.lan, tailscale: value.tailscale)
        try invitation.validate()
        guard invitation.expiresAt > now else { throw Failure.expired }
        guard invitation.expiresAt.timeIntervalSince(now) <= 330 else { throw Failure.invalid }
        return invitation
    }

    private func validate() throws {
        guard protocolVersion.isCompatible(with: .current), protocolVersion.supportsTransactionalPairing,
              !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              displayName.utf8.count <= 128, displayName.rangeOfCharacter(from: .controlCharacters) == nil,
              code.utf8.count == 12, code.utf8.allSatisfy({ "23456789ABCDEFGHJKMNPQRSTUVWXYZ".utf8.contains($0) }),
              lan?.isLAN != false, tailscale?.isTailscale != false,
              tailscale?.host.hasSuffix(".ts.net") != true else { throw Failure.invalid }
    }
}
