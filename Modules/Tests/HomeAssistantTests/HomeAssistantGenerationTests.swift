import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

@Suite(.timeLimit(.minutes(1)))
struct HomeAssistantGenerationTests {
    private let otherServer: HomeAssistantServer

    init() throws {
        otherServer = try HomeAssistantServer.parse("https://other.example")
    }

    @Test func switchingClosesTheOldSocketAndDropsItsReplies() async throws {
        let harness = try ConnectionHarness(
            FakeScript(),
            FakeScript().with { $0.states = #"{"light.other":{"s":"on","a":{}}}"# }
        )
        let (oldLog, old) = try await harness.connected()
        let subscription = try #require(old.sent("subscribe_entities").first?.id)
        // A change that still waits for its batch when the server changes.
        old.deliver(Fixtures.event(id: subscription, Fixtures.brightnessChange(10)))
        try await harness.timer(.milliseconds(250))

        let newLog = harness.connect(to: otherServer, generation: 2)
        try await harness.phase(.connected, in: newLog)
        try await harness.eventually("the old socket closes") { old.isClosed }
        try await harness.eventually("the old stream ends") { oldLog.hasEnded }
        old.deliver(Fixtures.event(id: subscription, Fixtures.brightnessChange(20)))
        harness.clock.advance(by: .milliseconds(250))
        await harness.settle()

        #expect(oldLog.changes.isEmpty)
        #expect(newLog.changes.isEmpty)
        #expect(newLog.replacements.map { $0.map(\.id.rawValue) } == [["light.other"]])
        #expect(newLog.updates.allSatisfy { $0.generation == 2 })
        #expect(harness.sockets.map(\.url.absoluteString)
            == ["ws://ha.example:8123/api/websocket", "wss://other.example/api/websocket"])
        #expect(harness.tokenOrigins == ["http://ha.example:8123", "https://other.example"])
    }

    /// The keychain can answer after the switch. That token must not reach any server.
    @Test func lateTokenIsNotSent() async throws {
        let waiting = LockIsolated<CheckedContinuation<Void, Never>?>(nil)
        let harness = try ConnectionHarness(token: { origin in
            guard origin == "http://ha.example:8123" else { return "other-token" }
            await withCheckedContinuation { continuation in waiting.setValue(continuation) }
            return "old-token"
        })
        _ = harness.connect()
        try await harness.eventually("the old token is asked for") { waiting.value != nil }
        let old = try await harness.socket(1)

        let newLog = harness.connect(to: otherServer, generation: 2)
        // The old answer may come before or after the new connection is up, but always after the switch.
        try await harness.eventually("the new attempt") { harness.sockets.count == 2 }
        waiting.value?.resume()
        try await harness.phase(.connected, in: newLog)
        await harness.settle()

        #expect(old.sent.isEmpty)
        let new = try await harness.socket(2)
        #expect(new.sent("auth").count == 1)
        #expect(new.sent.contains { $0.text.contains("old-token") } == false)
    }

    @Test func callsOfAnOlderGenerationAreNotSent() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.replies["call_service"] = .silence }, FakeScript())
        let call = try HomeAssistantServiceCall.make(.turnOn, for: makeEntity("switch.pump"))
        let (_, old) = try await harness.connected()
        let pending = harness.perform(call, generation: 1)
        try await harness.eventually("the call") { old.sent("call_service").count == 1 }

        let newLog = harness.connect(to: otherServer, generation: 2)
        #expect(try await harness.outcome(pending) == .failure(.unconfirmed))
        try await harness.phase(.connected, in: newLog)
        #expect(try await harness.outcome(harness.perform(call, generation: 1)) == .failure(.notConnected))
        #expect(try await harness.socket(2).sent("call_service").isEmpty)
        #expect(try await harness.outcome(harness.perform(call, generation: 2)) == .success)
    }
}
