import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

/// Bad handshakes, an unreadable token and broken frames.
@Suite(.timeLimit(.minutes(1)))
struct HomeAssistantRecoveryTests {
    /// The fake's `.notHomeAssistant` stands for a bad HTTP response, such as 502.
    @Test func badResponseAfterAConnectionIsRetried() async throws {
        let harness = try ConnectionHarness(FakeScript(), .failing(.notHomeAssistant), FakeScript())
        let (log, socket) = try await harness.connected()
        socket.fail()
        try await harness.phase(.waiting(attempt: 1, .unreachable), in: log)
        try await harness.elapse(.seconds(1))
        try await harness.phase(.waiting(attempt: 2, .unreachable), in: log)
        try await harness.elapse(.seconds(2))
        try await harness.phase(.connected, in: log)
    }

    @Test func anotherGenerationHasNotBeenConnected() async throws {
        let harness = try ConnectionHarness(FakeScript(), .failing(.notHomeAssistant))
        _ = try await harness.connected()
        let log = harness.connect(generation: 2)
        try await harness.phase(.failed(.notHomeAssistant), in: log)
    }

    @Test func unreadableTokenWaitsForTheUser() async throws {
        struct KeychainError: Error {}
        let fails = LockIsolated(true)
        let harness = try ConnectionHarness(token: { _ in
            if fails.value { throw KeychainError() }
            return ConnectionHarness.token
        })
        let log = harness.connect()
        try await harness.phase(.failed(.credentialUnavailable), in: log)
        let socket = try await harness.socket(1)
        try await harness.eventually("the socket closes") { socket.isClosed }
        harness.send(.didWake, .networkAvailable)
        await harness.settle()
        #expect(harness.clock.timers.isEmpty)
        #expect(harness.sockets.count == 1)
        #expect(socket.sent.isEmpty)

        fails.setValue(false)
        await harness.connection.retryNow()
        try await harness.phase(.connected, in: log)
    }

    @Test func brokenFrameAfterConnectingReconnects() async throws {
        let harness = try ConnectionHarness()
        let (log, socket) = try await harness.connected()
        socket.deliver("{")
        try await harness.phase(.waiting(attempt: 1, .protocolError), in: log)
        try await harness.eventually("the socket closes") { socket.isClosed }
        try await harness.elapse(.seconds(1))
        try await harness.phase(.connected, in: log)
    }

    @Test func newEntityListReportsMovedEntities() async throws {
        let harness = try ConnectionHarness()
        let (log, socket) = try await harness.connected()
        socket.change {
            $0.replies["config/entity_registry/list_for_display"] =
                .result(#"{"entities":[{"ei":"light.desk_lamp","ai":"living_room"}]}"#)
        }
        await harness.connection.refresh()
        try await harness.elapse(.milliseconds(250))
        try await harness.eventually("the lamp moves") {
            log.changes.contains { $0.entities.contains { $0.areaID == "living_room" } }
        }
    }
}
