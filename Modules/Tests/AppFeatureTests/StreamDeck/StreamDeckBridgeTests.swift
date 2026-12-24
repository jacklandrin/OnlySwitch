import Darwin
import Foundation
import Testing
@testable import AppFeature

@Suite
struct StreamDeckBridgeTests {
    /// The whole test target can keep the main thread busy for many seconds, and both ends wait for it.
    private static let timeLimit = 45

    @Test(arguments: [
        #"{"operation":"toggle","id":"4"}"#,
        #"{"operation":"toggle","id":"016"}"#,
        #"{"operation":"status","id":16}"#,
        #"{"operation":"list","id":"16"}"#,
        #"{"operation":"shortcut","id":"16"}"#,
        #"{"operation":"toggle"}"#
    ])
    func rejectsUnsupportedRequests(_ request: String) {
        #expect(StreamDeckRequest(frame: Data(request.utf8)) == nil)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [
        #"{"operation":"status","id":"16"}"# + "\n",
        #"{"operation":"status","id":"16"}"#,
        String(repeating: " ", count: 1_025)
    ])
    @MainActor
    func framesARequestAndWritesAResponse(_ request: String) async throws {
        var descriptors = [Int32](repeating: -1, count: 2)
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0)
        let server = try #require(StreamDeckSocketDescriptor(owning: descriptors[0]))
        let client = try #require(StreamDeckSocketDescriptor(owning: descriptors[1]))
        try #require(server.makeNonblocking())
        var noSignal: Int32 = 1
        try #require(
            setsockopt(server.rawValue, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0
        )

        let frames = AsyncStream.makeStream(of: Data?.self)
        let connection = StreamDeckConnection(
            descriptor: server,
            timeLimit: .seconds(Self.timeLimit),
            request: { frames.continuation.yield($0) },
            close: {
                frames.continuation.finish()
                Darwin.shutdown(server.rawValue, SHUT_WR)
            }
        )
        connection.start()
        defer { connection.stop() }

        async let exchange = Self.onOwnThread { try Self.exchange(request, using: client) }
        var iterator = frames.stream.makeAsyncIterator()
        let frame = try #require(await iterator.next())
        let expected = request.hasSuffix("\n") ? String(request.dropLast()) : nil
        #expect(frame.map { String(decoding: $0, as: UTF8.self) } == expected)
        connection.send(Data("response\n".utf8))
        let response = try await exchange
        #expect(response == "response\n")
    }

    @Test
    @MainActor
    func servesOneFramedRequestAndRemovesTheSocketOnStop() async throws {
        let directory = Self.makeDirectoryURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let bridge = StreamDeckBridge(directory: directory, connectionTimeLimit: .seconds(Self.timeLimit)) { request in
            request == .status(.keepAwake) ? .init(state: .on) : .init(error: .invalidRequest)
        }
        let path = directory.appendingPathComponent("streamdeck.sock").path()
        bridge.start()
        defer { bridge.stop() }

        let directoryInfo = try FileManager.default.attributesOfItem(atPath: directory.path())
        let socketInfo = try FileManager.default.attributesOfItem(atPath: path)
        #expect(directoryInfo[.posixPermissions] as? Int == 0o700)
        #expect(socketInfo[.posixPermissions] as? Int == 0o600)

        let valid = try await Self.exchange(#"{"operation":"status","id":"16"}"# + "\n", at: path)
        #expect(valid == "{\"state\":\"on\"}\n")
        let incomplete = try await Self.exchange(#"{"operation":"status","id":"16"}"#, at: path)
        #expect(incomplete == "{\"error\":\"invalidRequest\"}\n")
        let oversized = try await Self.exchange(String(repeating: " ", count: 1_025), at: path)
        #expect(oversized == "{\"error\":\"invalidRequest\"}\n")

        bridge.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test
    func preservesTheRunningSocketAndReclaimsAStaleOne() throws {
        let directory = Self.makeDirectoryURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("streamdeck.sock").path()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [
            .posixPermissions: 0o700
        ])
        try Self.createStaleSocket(at: path)

        let listener = try StreamDeckLocalSocket(directory: directory, backlog: 2)
        withExtendedLifetime(listener) {
            #expect(throws: StreamDeckLocalSocket.SetupFailure.lock) {
                try StreamDeckLocalSocket(directory: directory, backlog: 2)
            }
            #expect(FileManager.default.fileExists(atPath: path))
        }
    }

    private static func makeDirectoryURL() -> URL {
        URL(fileURLWithPath: "/tmp/onlyswitch-sd-\(UUID().uuidString)", isDirectory: true)
    }

    private static func createStaleSocket(at path: String) throws {
        let address = try StreamDeckLocalSocket.address(for: path)
        let socket = try #require(StreamDeckSocketDescriptor(owning: Darwin.socket(AF_UNIX, SOCK_STREAM, 0)))
        try #require(StreamDeckLocalSocket.withAddress(address, { Darwin.bind(socket.rawValue, $0, $1) }) == 0)
    }

    private static func exchange(_ request: String, at path: String) async throws -> String {
        try await onOwnThread {
            let address = try StreamDeckLocalSocket.address(for: path)
            let socket = try #require(StreamDeckSocketDescriptor(owning: Darwin.socket(AF_UNIX, SOCK_STREAM, 0)))
            try #require(StreamDeckLocalSocket.withAddress(address, { Darwin.connect(socket.rawValue, $0, $1) }) == 0)
            return try exchange(request, using: socket)
        }
    }

    /// The exchange blocks until the main thread answers. On a thread of Swift concurrency it would hold up other tests.
    private static func onOwnThread(_ work: @escaping @Sendable () throws -> String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            Thread.detachNewThread { continuation.resume(with: Result(catching: work)) }
        }
    }

    private static func exchange(_ request: String, using socket: StreamDeckSocketDescriptor) throws -> String {
        var noSignal: Int32 = 1
        try #require(
            setsockopt(socket.rawValue, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0
        )
        var timeout = timeval(tv_sec: timeLimit, tv_usec: 0)
        try #require(setsockopt(
            socket.rawValue, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)
        ) == 0)
        let bytes = Data(request.utf8)
        let written = bytes.withUnsafeBytes {
            Darwin.send(socket.rawValue, $0.baseAddress, $0.count, 0)
        }
        try #require(written == bytes.count)
        try #require(Darwin.shutdown(socket.rawValue, SHUT_WR) == 0)

        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while true {
            let count = Darwin.recv(socket.rawValue, &buffer, buffer.count, 0)
            if count == 0 { break }
            try #require(count > 0)
            received.append(contentsOf: buffer.prefix(count))
        }
        return String(decoding: received, as: UTF8.self)
    }
}
