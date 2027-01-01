import ComposableArchitecture
import Foundation
import Network
import Testing
@testable import HomeAssistant

/// A server on the loopback interface with a port chosen by the system.
private final class LoopbackServer: Sendable {
    enum Behavior: Sendable {
        /// A WebSocket that sends these messages and records what it receives.
        case webSocket([String])
        /// Answers the handshake with this HTTP response.
        case http(String)
    }

    private let listener: NWListener
    private let connections = LockIsolated<[NWConnection]>([])
    let received = LockIsolated<[String]>([])
    var accepted: Int { connections.value.count }

    init(_ behavior: Behavior) throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        if case .webSocket = behavior {
            parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        }
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [connections, received] connection in
            connections.withValue { $0.append(connection) }
            connection.start(queue: .global())
            switch behavior {
            case let .webSocket(messages):
                for message in messages {
                    let context = NWConnection.ContentContext(
                        identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]
                    )
                    connection.send(content: Data(message.utf8), contentContext: context, completion: .idempotent)
                }
                Self.read(connection, into: received)
            case let .http(response):
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                    connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
    }

    private static func read(_ connection: NWConnection, into received: LockIsolated<[String]>) {
        connection.receiveMessage { data, _, _, error in
            guard error == nil, let data, !data.isEmpty else { return }
            received.withValue { $0.append(String(decoding: data, as: UTF8.self)) }
            read(connection, into: received)
        }
    }

    func start() async throws -> URL {
        let states = AsyncStream<NWListener.State> { continuation in
            listener.stateUpdateHandler = { continuation.yield($0) }
        }
        listener.start(queue: .global())
        for await state in states {
            if case .ready = state, let port = listener.port {
                return try #require(URL(string: "ws://127.0.0.1:\(port.rawValue)/api/websocket"))
            }
            if case let .failed(error) = state { throw error }
        }
        throw CancellationError()
    }

    func stop() {
        listener.cancel()
        connections.value.forEach { $0.cancel() }
    }
}

/// The real `URLSessionWebSocketTask`, without a Home Assistant.
@Suite(.timeLimit(.minutes(1)))
struct HomeAssistantLiveSocketTests {
    private func withServer(
        _ behavior: LoopbackServer.Behavior,
        _ body: (LoopbackServer, HomeAssistantURLSessionSocket) async throws -> Void
    ) async throws {
        let server = try LoopbackServer(behavior)
        defer { server.stop() }
        let socket = HomeAssistantURLSessionSocket(url: try await server.start())
        do {
            try await body(server, socket)
        } catch {
            await socket.close()
            throw error
        }
        await socket.close()
    }

    @Test func exchangesTextMessages() async throws {
        try await withServer(.webSocket([Fixtures.authRequired])) { server, socket in
            #expect(try await socket.receive() == Data(Fixtures.authRequired.utf8))
            try await socket.send("hello")
            while server.received.value.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            #expect(server.received.value == ["hello"])
        }
    }

    /// The system's default limit is 1 MiB.
    @Test func receivesMessagesAboveTheDefaultLimit() async throws {
        try await withServer(.webSocket([String(repeating: "x", count: 4 << 20)])) { _, socket in
            let message = try await socket.receive()
            #expect(message.count == 4 << 20)
        }
    }

    @Test func refusesMessagesAboveItsLimit() async throws {
        try await withServer(.webSocket([String(repeating: "x", count: (16 << 20) + 1)])) { _, socket in
            await #expect(throws: HomeAssistantFailure.messageTooLarge) { try await socket.receive() }
        }
    }

    @Test(arguments: [false, true])
    func cancellingReceiveEndsIt(beforeItStarts: Bool) async throws {
        try await withServer(.webSocket([])) { _, socket in
            let task = Task {
                if beforeItStarts { try? await Task.sleep(for: .seconds(60)) }
                return try await socket.receive()
            }
            if !beforeItStarts { try await Task.sleep(for: .milliseconds(100)) }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }

    @Test func closingEndsAPendingReceive() async throws {
        try await withServer(.webSocket([])) { _, socket in
            let task = Task { try await socket.receive() }
            try await Task.sleep(for: .milliseconds(100))
            await socket.close()
            await #expect(throws: HomeAssistantFailure.self) { try await task.value }
            await #expect(throws: HomeAssistantFailure.self) { try await socket.send("late") }
        }
    }

    @Test func otherHTTPAnswersAreNotHomeAssistant() async throws {
        let response = "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        try await withServer(.http(response)) { _, socket in
            await #expect(throws: HomeAssistantFailure.notHomeAssistant) { try await socket.receive() }
        }
    }

    @Test func redirectIsNotFollowed() async throws {
        let target = try LoopbackServer(.webSocket([Fixtures.authRequired]))
        defer { target.stop() }
        let location = try await target.start().absoluteString.replacingOccurrences(of: "ws://", with: "http://")
        let response = "HTTP/1.1 302 Found\r\nLocation: \(location)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        try await withServer(.http(response)) { _, socket in
            await #expect(throws: HomeAssistantFailure.notHomeAssistant) { try await socket.receive() }
        }
        #expect(target.accepted == 0)
    }
}
