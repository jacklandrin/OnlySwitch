import Foundation
import RemoteCore
import RemoteTransport
import Testing
@testable import AppFeature

struct RemoteHostTrackpadTests {
    private static let pairingCode = "ABCDEFGH2345"

    @Test(.timeLimit(.minutes(1)))
    func trackpadEventsReachClientInOrderAndSanitized() async throws {
        let spy = TrackpadSpy(granted: true)
        let (host, client) = try await connect(spy: spy)
        defer { Task { await host.stop() } }

        try await client.sendMessage(.trackpadEvents([.move(dx: 1, dy: 2), .click(button: .left, count: 1)]))
        try await client.sendMessage(.trackpadEvents([.zoom(step: 4), .move(dx: 99_999, dy: 0), .buttonDown(.left)]))
        try await client.sendMessage(.ping(21))
        #expect(try await client.nextMessage() == .pong(21))

        let batches = await spy.batches
        #expect(batches.map(\.events) == [
            [.move(dx: 1, dy: 2), .click(button: .left, count: 1)],
            [.zoom(step: 1), .move(dx: 4_000, dy: 0), .buttonDown(.left)],
        ])
        #expect(Set(batches.map(\.sessionID)).count == 1)
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func statusRequestRepliesWithClientStatus(granted: Bool) async throws {
        let spy = TrackpadSpy(granted: granted)
        let (host, client) = try await connect(spy: spy)
        defer { Task { await host.stop() } }

        try await client.sendMessage(.trackpadStatusRequest(prompt: true))
        #expect(try await client.nextMessage() == .trackpadStatus(.init(accessibilityGranted: granted)))
        try await client.sendMessage(.trackpadStatusRequest(prompt: false))
        #expect(try await client.nextMessage() == .trackpadStatus(.init(accessibilityGranted: granted)))
        #expect(await spy.statusPrompts == [true, false])
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func deniedPermissionIsReportedOnceWithoutClosingSession() async throws {
        let spy = TrackpadSpy(granted: false)
        let (host, client) = try await connect(spy: spy)
        defer { Task { await host.stop() } }

        try await client.sendMessage(.trackpadEvents([.move(dx: 1, dy: 0)]))
        try await client.sendMessage(.trackpadEvents([.move(dx: 2, dy: 0)]))
        try await client.sendMessage(.ping(31))
        #expect(try await client.nextMessage() == .trackpadStatus(.init(accessibilityGranted: false)))
        #expect(try await client.nextMessage() == .pong(31))

        // Once posting succeeds again, a later denial is reported again.
        await spy.setGranted(true)
        try await client.sendMessage(.trackpadEvents([.move(dx: 3, dy: 0)]))
        try await client.sendMessage(.ping(32))
        #expect(try await client.nextMessage() == .pong(32))

        await spy.setGranted(false)
        try await client.sendMessage(.trackpadEvents([.move(dx: 4, dy: 0)]))
        try await client.sendMessage(.ping(33))
        #expect(try await client.nextMessage() == .trackpadStatus(.init(accessibilityGranted: false)))
        #expect(try await client.nextMessage() == .pong(33))
        #expect(await spy.batches.count == 4)
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func deniedStatusReplySuppressesTheEventDenial() async throws {
        let spy = TrackpadSpy(granted: false)
        let (host, client) = try await connect(spy: spy)
        defer { Task { await host.stop() } }

        try await client.sendMessage(.trackpadStatusRequest(prompt: false))
        #expect(try await client.nextMessage() == .trackpadStatus(.init(accessibilityGranted: false)))
        try await client.sendMessage(.trackpadEvents([.move(dx: 1, dy: 0)]))
        try await client.sendMessage(.ping(41))
        #expect(try await client.nextMessage() == .pong(41))
        await client.close()
    }

    @Test(.timeLimit(.minutes(1)))
    func sessionEndReleasesTrackpadState() async throws {
        let spy = TrackpadSpy(granted: true)
        let (host, client) = try await connect(spy: spy)
        defer { Task { await host.stop() } }

        try await client.sendMessage(.trackpadEvents([.buttonDown(.left)]))
        try await client.sendMessage(.ping(51))
        #expect(try await client.nextMessage() == .pong(51))
        let sessionID = try #require(await spy.batches.first?.sessionID)
        #expect(await spy.endedSessions.isEmpty)

        await client.close()
        await spy.waitForEndSession()
        #expect(await spy.endedSessions.contains(sessionID))
    }

    @Test(.timeLimit(.minutes(1)))
    func hostStopReleasesTrackpadState() async throws {
        let spy = TrackpadSpy(granted: true)
        let (host, client) = try await connect(spy: spy)

        try await client.sendMessage(.trackpadEvents([.buttonDown(.left)]))
        try await client.sendMessage(.ping(52))
        #expect(try await client.nextMessage() == .pong(52))
        let sessionID = try #require(await spy.batches.first?.sessionID)

        await host.closeSessionsForTesting()
        await spy.waitForEndSession()
        #expect(await spy.endedSessions.contains(sessionID))
        await client.close()
        await host.stop()
    }

    @Test(.timeLimit(.minutes(1)), arguments: [
        RemoteMessage.trackpadEvents([.move(dx: 1, dy: 1)]),
        RemoteMessage.trackpadStatusRequest(prompt: true),
    ])
    func oldProtocolPeerIsRejected(message: RemoteMessage) async throws {
        let spy = TrackpadSpy(granted: true)
        let (host, client) = try await connect(spy: spy, version: .init(major: 1, minor: 11))
        defer { Task { await host.stop() } }

        try await client.sendMessage(message)
        await #expect(throws: (any Error).self) {
            _ = try await client.nextMessage()
        }
        #expect(await spy.batches.isEmpty)
        #expect(await spy.statusPrompts.isEmpty)
        await client.close()
    }

    private func connect(
        spy: TrackpadSpy,
        version: RemoteProtocolVersion = .current
    ) async throws -> (RemoteHost, RemoteHostTestClient) {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(
            catalog: [],
            router: router,
            pairingCode: Self.pairingCode,
            trackpad: spy.client
        )
        let endpoint = try await host.startForTesting(port: 0)
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: version)
        try await client.pair(code: Self.pairingCode)
        return (host, client)
    }
}

private actor TrackpadSpy {
    struct Batch: Equatable {
        let sessionID: UUID
        let events: [RemoteTrackpadEvent]
    }

    private var granted: Bool
    private(set) var statusPrompts: [Bool] = []
    private(set) var batches: [Batch] = []
    private(set) var endedSessions: [UUID] = []
    private var endWaiters: [CheckedContinuation<Void, Never>] = []

    init(granted: Bool) {
        self.granted = granted
    }

    nonisolated var client: RemoteTrackpadClient {
        RemoteTrackpadClient(
            status: { prompt in await self.status(prompt: prompt) },
            perform: { sessionID, events in await self.perform(sessionID: sessionID, events: events) },
            endSession: { sessionID in await self.endSession(sessionID) }
        )
    }

    func setGranted(_ granted: Bool) { self.granted = granted }

    func waitForEndSession() async {
        guard endedSessions.isEmpty else { return }
        await withCheckedContinuation { endWaiters.append($0) }
    }

    private func status(prompt: Bool) -> RemoteTrackpadStatus {
        statusPrompts.append(prompt)
        return .init(accessibilityGranted: granted)
    }

    private func perform(sessionID: UUID, events: [RemoteTrackpadEvent]) -> Bool {
        batches.append(.init(sessionID: sessionID, events: events))
        return granted
    }

    private func endSession(_ sessionID: UUID) {
        endedSessions.append(sessionID)
        for waiter in endWaiters { waiter.resume() }
        endWaiters.removeAll()
    }
}
