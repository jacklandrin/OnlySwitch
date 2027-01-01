import Foundation
import Testing
@testable import HomeAssistant

struct HomeAssistantServerTests {
    @Test(arguments: [
        // A missing port means the default port of the scheme, not 8123.
        ("192.168.1.20", "http://192.168.1.20", "ws://192.168.1.20/api/websocket"),
        ("http://192.168.1.20", "http://192.168.1.20", "ws://192.168.1.20/api/websocket"),
        ("http://192.168.1.20/lovelace/0", "http://192.168.1.20", "ws://192.168.1.20/api/websocket"),
        ("homeassistant.local:8123", "http://homeassistant.local:8123", "ws://homeassistant.local:8123/api/websocket"),
        ("localhost", "http://localhost", "ws://localhost/api/websocket"),
        ("https://ha.example", "https://ha.example", "wss://ha.example/api/websocket"),
        ("https://ha.example:8123/", "https://ha.example:8123", "wss://ha.example:8123/api/websocket"),
        ("  http://ha.example:8123/a/b?c=d&e=http://x#f \n", "http://ha.example:8123", "ws://ha.example:8123/api/websocket"),
        ("http://ha.example?c=d", "http://ha.example", "ws://ha.example/api/websocket"),
        ("http://[FD00::1]:8123/lovelace", "http://[fd00::1]:8123", "ws://[fd00::1]:8123/api/websocket"),
        ("[::1]:8123", "http://[::1]:8123", "ws://[::1]:8123/api/websocket"),
    ])
    func reducesInputToOrigin(input: String, origin: String, webSocket: String) throws {
        let server = try HomeAssistantServer.parse(input)
        #expect(server.origin == origin)
        #expect(server.webSocketURL.absoluteString == webSocket)
    }

    @Test(arguments: [
        ("HTTP://HA.Example", "http://ha.example"),
        ("http://ha.example:80/", "http://ha.example"),
        ("HTTPS://HA.Example:443", "https://ha.example"),
        // The default port of the other scheme is a real difference.
        ("http://ha.example:443", "http://ha.example:443"),
        ("https://ha.example:80", "https://ha.example:80"),
    ])
    func equalServersHaveEqualOrigins(input: String, origin: String) throws {
        #expect(try HomeAssistantServer.parse(input).origin == origin)
    }

    @Test func originCanBeParsedAgain() throws {
        let server = try HomeAssistantServer.parse("https://[FD00::1]:8123/x")
        #expect(server.origin == "https://[fd00::1]:8123")
        #expect(try HomeAssistantServer.parse(server.origin) == server)
    }

    @Test(arguments: [
        ("", HomeAssistantAddressError.empty),
        (" \n ", .empty),
        ("ftp://ha.example", .unsupportedScheme),
        ("ws://ha.example", .unsupportedScheme),
        ("file:///etc/passwd", .unsupportedScheme),
        ("http://user:secret@ha.example", .userInfoNotAllowed),
        ("user@ha.example", .userInfoNotAllowed),
        ("http://", .invalid),
        ("http://:8123", .invalid),
        ("http:///lovelace", .invalid),
        ("http://ha.example:99999", .invalid),
        ("http://ha.example:0", .invalid),
        ("http://ha.example:port", .invalid),
        ("my home", .invalid),
    ])
    func rejectsOtherInput(input: String, error: HomeAssistantAddressError) {
        #expect(throws: error) { try HomeAssistantServer.parse(input) }
    }

    @Test func onlyHTTPSIsEncrypted() throws {
        #expect(try HomeAssistantServer.parse("https://ha.example").isEncrypted)
        #expect(try HomeAssistantServer.parse("http://ha.example").isEncrypted == false)
    }

    @Test(arguments: [
        "localhost", "127.0.0.1", "127.8.9.1", "[::1]",
        "10.1.2.3", "172.16.0.1", "172.31.255.254", "192.168.1.20", "169.254.1.1",
        "100.64.0.1", "100.127.255.254",
        "[fc00::1]", "[fd12:3456::1]", "[fe80::1]", "[febf::1]",
        "homeassistant", "homeassistant.local", "HA.LOCAL", "ha.home.arpa", "ha.tailnet.ts.net",
    ])
    func localHosts(host: String) throws {
        #expect(try HomeAssistantServer.parse("http://\(host):8123").isLocal)
    }

    @Test(arguments: [
        "ha.example", "203.0.113.5", "[2001:db8::1]", "[fec0::1]",
        // Right outside the ranges.
        "11.0.0.1", "172.15.0.1", "172.32.0.1", "192.169.1.1", "169.253.1.1", "100.63.255.255", "100.128.0.1",
        // Public names that look local.
        "local.example", "10.example.com", "192.168.1.20.example", "evil-ts.net", "ts.net.example", "fd12.example",
    ])
    func publicHosts(host: String) throws {
        #expect(try HomeAssistantServer.parse("http://\(host):8123").isLocal == false)
    }

    /// The system resolver reads these as 203.0.113.5, although they have no dot like a local name.
    @Test(arguments: ["3405803781", "0xcb007105"])
    func numericNotationOfPublicAddressIsNotLocal(host: String) {
        let server = try? HomeAssistantServer.parse("http://\(host)")
        #expect(server?.isLocal != true)
    }

    /// A stored origin also comes from imported backups.
    @Test(arguments: [
        (nil, nil), ("", nil), ("  ", nil), ("ftp://ha.local", nil), ("http://me:pw@ha.local", nil),
        ("http://ha.local", "http://ha.local"), ("HTTPS://HA.example:443/lovelace", "https://ha.example"),
    ])
    func storedOriginIsParsed(stored: String?, origin: String?) {
        #expect(HomeAssistantServer.stored(stored)?.origin == origin)
    }
}
