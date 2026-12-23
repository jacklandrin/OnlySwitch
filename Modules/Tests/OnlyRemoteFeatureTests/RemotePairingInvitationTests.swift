import Foundation
import RemoteCore
import Testing

struct RemotePairingInvitationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func invitationRoundTripsUntilExactExpiry() throws {
        let invitation = RemotePairingInvitation(
            macID: UUID(), displayName: "Studio 工作室", protocolVersion: .current,
            code: "23456789ABCD", expiresAt: now.addingTimeInterval(300),
            lan: try RemoteDirectEndpoint(host: "192.168.1.40", port: 47831),
            tailscale: try RemoteDirectEndpoint(host: "100.80.20.1", port: 47831)
        )
        let text = try invitation.encoded()
        #expect(try RemotePairingInvitation.decode(text, now: now) == invitation)
        #expect((try? RemotePairingInvitation.decode(text, now: invitation.expiresAt)) == nil)
        #expect((try? RemotePairingInvitation.decode(text + String(repeating: " ", count: 2048), now: now)) == nil)
        for (original, invalid) in [
            ("onlyremote-pairing-v1", "onlyremote-pairing-v2"),
            ("23456789ABCD", "23456789ABCI"),
            ("192.168.1.40", "127.0.0.1"),
            ("100.80.20.1", "192.168.1.41"),
            ("47831", "0")
        ] {
            let modified = text.replacingOccurrences(of: original, with: invalid)
            try #require(modified != text)
            #expect((try? RemotePairingInvitation.decode(modified, now: now)) == nil)
        }
    }

    @Test func bonjourOnlyInvitationRequiresCompatibleTransactionalProtocol() throws {
        func invitation(version: RemoteProtocolVersion) -> RemotePairingInvitation {
            RemotePairingInvitation(
                macID: UUID(), displayName: "Studio", protocolVersion: version,
                code: "23456789ABCD", expiresAt: now.addingTimeInterval(300), lan: nil, tailscale: nil
            )
        }
        let current = invitation(version: .current)
        #expect(try RemotePairingInvitation.decode(current.encoded(), now: now) == current)
        for version in [RemoteProtocolVersion(major: 1, minor: 1), .init(major: 2, minor: 2)] {
            let incompatible = invitation(version: version)
            #expect((try? RemotePairingInvitation.decode(incompatible.encoded(), now: now)) == nil)
        }
    }

    @Test(arguments: [
        "", "127.0.0.1", "::1", "8.8.8.8", "100.63.255.255", "100.128.0.0",
        "100.080.020.1", "100.80.20.1:22", "user@host.ts.net", "host.ts.net/path",
        "studio.ts.net.example.org", "https://studio.ts.net", "studio..ts.net"
    ])
    func invalidHostsAreRejected(_ host: String) {
        #expect((try? RemoteDirectEndpoint(host: host, port: 47831)) == nil)
    }

    @Test(arguments: ["100.64.0.0", "100.127.255.255", "fd7a:115c:a1e0::1", "studio.example.ts.net"])
    func validTailscaleHostsRequireNonzeroPorts(_ host: String) throws {
        let address = try RemoteDirectEndpoint(host: host, port: RemotePairingInvitation.defaultPort)
        #expect(address.port == 47831)
        #expect((try? RemoteDirectEndpoint(host: host, port: 0)) == nil)
    }
}
