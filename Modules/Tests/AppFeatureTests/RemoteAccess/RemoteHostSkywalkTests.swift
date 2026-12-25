import Foundation
import RemoteCore
import RemoteTransport
import Testing
@testable import AppFeature

@Suite(.timeLimit(.minutes(1)))
struct RemoteHostSkywalkTests {
    private static let pairingCode = "ABCDEFGH2345"
    private let id = UUID()

    private func voice(_ content: RemoteSkywalkVoiceMessage.Content) -> RemoteMessage {
        .skywalkVoice(.init(utteranceID: id, content: content))
    }
    private func status(_ state: RemoteSkywalkVoiceState) -> RemoteMessage { .skywalkVoiceStatus(.init(utteranceID: id, state: state)) }

    @Test func messagesArriveInOrder() async throws {
        let spy = SkywalkSpy()
        let (host, client) = try await connect(spy.client)
        defer { Task { await host.stop() } }
        let chunks = (0..<20).map { RemoteSkywalkVoiceMessage.Content.audio(Data([UInt8($0), 0])) }
        let contents = [.begin] + chunks + [.end]
        for content in contents { try await client.sendMessage(voice(content)) }
        try await client.sendMessage(.ping(21))
        // The spy never answers, which does not hold the session up.
        #expect(try await client.nextMessage() == .pong(21))
        #expect(spy.received.map(\.message) == contents.map { .init(utteranceID: id, content: $0) })
        #expect(Set(spy.received.map(\.sessionID)).count == 1)
        await client.close()
    }

    @Test func statusesReachThePhoneInOrder() async throws {
        let spy = SkywalkSpy()
        let (host, client) = try await connect(spy.client)
        defer { Task { await host.stop() } }
        try await client.sendMessage(voice(.begin))
        try await client.sendMessage(.ping(22))
        #expect(try await client.nextMessage() == .pong(22))
        let report = try #require(spy.reports.first)
        let states: [RemoteSkywalkVoiceState] = [.listening, .transcribing, .finished]
        for state in states { report(.init(utteranceID: id, state: state)) }
        for state in states { #expect(try await client.nextMessage() == status(state)) }
        await client.close()
    }

    @Test(arguments: [true, false])
    func theEndOfTheSessionIsPassedOn(isClosedByThePhone: Bool) async throws {
        let spy = SkywalkSpy()
        let (host, client) = try await connect(spy.client)
        try await client.sendMessage(voice(.begin))
        try await client.sendMessage(.ping(23))
        #expect(try await client.nextMessage() == .pong(23))
        let sessionID = try #require(spy.received.first?.sessionID)
        #expect(spy.endedSessions.isEmpty)
        if isClosedByThePhone { await client.close() } else { await host.closeSessionsForTesting() }
        var ends = spy.ends.makeAsyncIterator()
        #expect(await ends.next() == sessionID)
        // Skywalk may still finish what was said. Nobody is there to be told.
        spy.reports.first?(.init(utteranceID: id, state: .finished))
        await client.close()
        await host.stop()
    }

    @Test func anUnsupportedMacAnswers() async throws {
        let (host, client) = try await connect(.unavailable)
        defer { Task { await host.stop() } }
        for content in [RemoteSkywalkVoiceMessage.Content.begin, .audio(Data([1, 0])), .end] { try await client.sendMessage(voice(content)) }
        #expect(try await client.nextMessage() == status(.failed(.unsupported)))
        try await client.sendMessage(.ping(24))
        #expect(try await client.nextMessage() == .pong(24))
        await client.close()
    }

    @Test(arguments: [RemoteSkywalkVoiceMessage.Content.begin, .audio(Data([1, 0])), .end, .cancel])
    func anOldPeerIsRejected(content: RemoteSkywalkVoiceMessage.Content) async throws {
        let spy = SkywalkSpy()
        let (host, client) = try await connect(spy.client, version: .init(major: 1, minor: 13))
        defer { Task { await host.stop() } }
        try await client.sendMessage(voice(content))
        await #expect(throws: (any Error).self) { _ = try await client.nextMessage() }
        #expect(spy.received.isEmpty)
        await client.close()
    }

    private func connect(
        _ skywalk: RemoteSkywalkClient, version: RemoteProtocolVersion = .current
    ) async throws -> (RemoteHost, RemoteHostTestClient) {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: Self.pairingCode, skywalk: skywalk)
        let endpoint = try await host.startForTesting(port: 0)
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: version)
        try await client.pair(code: Self.pairingCode)
        return (host, client)
    }
}

private final class SkywalkSpy: @unchecked Sendable {
    struct Received: Equatable {
        let sessionID: UUID
        let message: RemoteSkywalkVoiceMessage
    }

    // Safe: everything mutable is only touched under the lock.
    private let lock = NSLock()
    private var storedReceived: [Received] = []
    private var storedReports: [RemoteSkywalkClient.Report] = []
    private var storedEnds: [UUID] = []
    let ends: AsyncStream<UUID>
    private let ended: AsyncStream<UUID>.Continuation

    init() { (ends, ended) = AsyncStream.makeStream(of: UUID.self) }

    var received: [Received] { lock.withLock { storedReceived } }
    var reports: [RemoteSkywalkClient.Report] { lock.withLock { storedReports } }
    var endedSessions: [UUID] { lock.withLock { storedEnds } }

    var client: RemoteSkywalkClient {
        RemoteSkywalkClient(
            handle: { sessionID, message, report in
                self.lock.withLock {
                    self.storedReceived.append(.init(sessionID: sessionID, message: message))
                    self.storedReports.append(report)
                }
            },
            endSession: { sessionID in
                self.lock.withLock { self.storedEnds.append(sessionID) }
                self.ended.yield(sessionID)
            }
        )
    }
}
