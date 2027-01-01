import Foundation
import Testing
@testable import HomeAssistant

@Suite(.timeLimit(.minutes(1)))
struct HomeAssistantConnectionTests {
    private static let loadingRequests = [
        "supported_features", "config/entity_registry/list_for_display", "config/device_registry/list",
        "config/area_registry/list", "subscribe_entities",
    ]

    private func lampCall(_ action: HomeAssistantAction = .turnOn) throws -> HomeAssistantServiceCall {
        try HomeAssistantServiceCall.make(action, for: makeEntity("light.desk_lamp", colorModes: ["brightness"]))
    }

    // MARK: Connecting

    @Test func loadsInOrderWithIncreasingIDs() async throws {
        let harness = try ConnectionHarness()
        let (log, socket) = try await harness.connected()

        #expect(log.phases == [.connecting, .authenticating, .loading, .connected])
        #expect(log.updates.allSatisfy { $0.generation == 1 })
        #expect(socket.sent.map(\.type) == ["auth"] + Self.loadingRequests)
        #expect(socket.sent.first?.id == nil)
        let ids = socket.sent.dropFirst().compactMap(\.id)
        #expect(ids.count == Self.loadingRequests.count)
        #expect(zip(ids, ids.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func reportsEntitiesJoinedWithRegistry() async throws {
        let harness = try ConnectionHarness()
        let (log, _) = try await harness.connected()

        let entities = try #require(log.replacements.first)
        #expect(Dictionary(uniqueKeysWithValues: entities.map { ($0.id.rawValue, $0) }) == [
            "light.desk_lamp": HomeAssistantEntity(
                id: try entityID("light.desk_lamp"), name: "Desk Lamp", state: .on,
                attributes: HomeAssistantAttributes(friendlyName: "Desk Lamp", brightness: 128, supportedColorModes: ["brightness"]),
                areaID: "office", deviceID: "dev-lamp"
            ),
            "switch.pump": HomeAssistantEntity(
                id: try entityID("switch.pump"), name: "Pump", state: .off,
                attributes: HomeAssistantAttributes(friendlyName: "Pump"), isHiddenByDefault: true
            ),
        ])
        #expect(log.registries.last?.areas["office"]?.name == "Office")
        #expect(log.registries.last?.devices["dev-lamp"]?.name == "Lamp by the Window")
    }

    @Test func tokenIsSentOnlyWhenAskedFor() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.greeting = nil })
        _ = harness.connect()
        let socket = try await harness.socket(1)
        try await harness.idle(socket)
        await harness.settle()
        #expect(socket.sent.isEmpty)
        #expect(harness.tokenOrigins.isEmpty)
        #expect(socket.url.absoluteString == "ws://ha.example:8123/api/websocket")

        socket.deliver(Fixtures.authRequired)
        try await harness.eventually("auth is sent") { socket.sent.isEmpty == false }
        let expected = #"{"type":"auth","access_token":"\#(ConnectionHarness.token)"}"#
        #expect(try json(socket.sent[0].text) == json(expected))
        #expect(harness.tokenOrigins == ["http://ha.example:8123"])
    }

    @Test func missingTokenWaitsForTheUser() async throws {
        let harness = try ConnectionHarness(token: { _ in nil })
        let log = harness.connect()
        try await harness.phase(.needsToken, in: log)
        let socket = try await harness.socket(1)
        try await harness.eventually("the socket closes") { socket.isClosed }
        await harness.settle()
        #expect(socket.sent.isEmpty)
        #expect(harness.sockets.count == 1)
        #expect(harness.clock.timers.isEmpty)
    }

    /// One frame with the subscription result and the first event.
    @Test func acceptsCoalescedFrames() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.coalesces = true })
        let (log, _) = try await harness.connected()
        #expect(log.replacements.first?.count == 2)
    }

    @Test(arguments: loadingRequests.dropLast())
    func onlyTheSubscriptionIsEssential(request: String) async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.replies[request] = .failure })
        let (log, _) = try await harness.connected()
        #expect(log.replacements.first?.count == 2)
    }

    @Test func malformedRegistriesOnlyLoseGrouping() async throws {
        let harness = try ConnectionHarness(FakeScript().with { script in
            for request in Self.loadingRequests where request.hasPrefix("config/") { script.replies[request] = .result(#""?""#) }
        })
        let (log, _) = try await harness.connected()
        let lamp = try #require(log.replacements.first?.first { $0.id.rawValue == "light.desk_lamp" })
        #expect(lamp.name == "Desk Lamp")
        #expect(lamp.areaID == nil)
    }

    @Test func emptyInstallationConnectsAfterTwoSeconds() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.states = nil })
        let log = harness.connect()
        try await harness.timer(.seconds(2))
        #expect(log.phases.contains(.connected) == false)
        try await harness.elapse(.seconds(2))
        try await harness.phase(.connected, in: log)
        try await harness.eventually("an empty home is reported") { log.replacements == [[]] }
    }

    // MARK: Failures without retry

    @Test func rejectedTokenIsNeverTriedAgain() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.authReply = Fixtures.authInvalid }, FakeScript())
        let log = harness.connect()
        try await harness.phase(.authenticationFailed, in: log)
        #expect(try await harness.socket(1).isClosed)

        harness.send(.didWake, .networkAvailable)
        await harness.settle()
        #expect(harness.clock.timers.isEmpty)
        harness.clock.advance(by: .seconds(600))
        await harness.settle()
        #expect(harness.sockets.count == 1)

        // Only the user may start the next attempt.
        await harness.connection.retryNow()
        try await harness.phase(.connected, in: log)
        #expect(harness.sockets.count == 2)
    }

    @Test(arguments: [
        (FakeScript.failing(.certificate), HomeAssistantFailure.certificate),
        (.failing(.notHomeAssistant), .notHomeAssistant),
        (FakeScript().with { $0.greeting = "<html></html>" }, .notHomeAssistant),
        (FakeScript().with { $0.greeting = #"{"hello":"world"}"# }, .notHomeAssistant),
        (FakeScript().with { $0.replies["subscribe_entities"] = .failure }, .protocolError),
    ])
    func permanentFailuresStop(script: FakeScript, failure: HomeAssistantFailure) async throws {
        let harness = try ConnectionHarness(script)
        let log = harness.connect()
        try await harness.phase(.failed(failure), in: log)
        harness.send(.didWake, .networkAvailable)
        await harness.settle()
        #expect(harness.clock.timers.isEmpty)
        #expect(harness.sockets.count == 1)
    }

    @Test func tooLargeMessageStops() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.replies["subscribe_entities"] = .silence })
        let log = harness.connect()
        let socket = try await harness.socket(1)
        try await harness.eventually("the subscription is sent") { socket.sent("subscribe_entities").count == 1 }
        socket.fail(.messageTooLarge)
        try await harness.phase(.failed(.messageTooLarge), in: log)
        await harness.settle()
        #expect(harness.clock.timers.isEmpty)
        #expect(harness.sockets.count == 1)
    }

    // MARK: Deadlines and retries

    @Test(arguments: [
        (FakeScript().with { $0.greeting = nil }, HomeAssistantPhase.connecting, 10),
        (FakeScript().with { $0.replies["subscribe_entities"] = .silence }, .loading, 20),
    ])
    func silentServerRunsIntoDeadline(script: FakeScript, phase: HomeAssistantPhase, seconds: Int) async throws {
        let harness = try ConnectionHarness(script)
        let log = harness.connect()
        try await harness.phase(phase, in: log)
        try await harness.timer(.seconds(seconds))
        let socket = try await harness.socket(1)

        harness.clock.advance(by: .seconds(seconds) - .milliseconds(1))
        await harness.settle()
        #expect(socket.isClosed == false)
        try await harness.elapse(.milliseconds(1))
        try await harness.phase(.waiting(attempt: 1, .unreachable), in: log)
        try await harness.eventually("the socket closes") { socket.isClosed }
    }

    /// The time for the auth reply starts anew with `auth_required`.
    @Test func silenceAfterAuthRunsIntoItsOwnDeadline() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.greeting = nil; $0.authReply = nil })
        let log = harness.connect()
        try await harness.timer(.seconds(10))
        harness.clock.advance(by: .seconds(4))
        let socket = try await harness.socket(1)
        socket.deliver(Fixtures.authRequired)
        try await harness.phase(.authenticating, in: log)
        try await harness.elapse(.seconds(10))
        try await harness.phase(.waiting(attempt: 1, .unreachable), in: log)
        try await harness.eventually("the socket closes") { socket.isClosed }
    }

    @Test func backoffGrowsWhileTheServerIsGone() async throws {
        let harness = try ConnectionHarness(.failing(.unreachable))
        let log = harness.connect()
        for (index, seconds) in [1, 2, 4, 8, 16, 30, 60, 60].enumerated() {
            try await harness.phase(.waiting(attempt: index + 1, .unreachable), in: log)
            #expect(harness.sockets.count == index + 1)
            try await harness.elapse(.seconds(seconds))
        }
    }

    @Test(arguments: [(1, 1), (2, 2), (3, 4), (4, 8), (5, 16), (6, 30), (7, 60), (8, 60), (10_000, 60)])
    func backoffDelay(attempt: Int, seconds: Double) {
        #expect(HomeAssistantBackoff.delay(attempt: attempt, jitter: 0) == .seconds(seconds))
        for jitter in [-1.0, 1.0] {
            let delay = HomeAssistantBackoff.delay(attempt: attempt, jitter: jitter) / .seconds(1)
            #expect(abs(delay - seconds * (1 + 0.2 * jitter)) < 0.000_1)
        }
    }

    /// A server that accepts connections and drops them at once must not reset the backoff.
    @Test func backoffResetsOnlyAfterAStableMinute() async throws {
        let harness = try ConnectionHarness(.failing(.unreachable), FakeScript())
        let log = harness.connect()
        try await harness.elapse(.seconds(1))
        try await harness.phase(.connected, in: log)
        try await harness.socket(2).fail()
        try await harness.phase(.waiting(attempt: 2, .unreachable), in: log)
        try await harness.elapse(.seconds(2))

        try await harness.phase(.connected, in: log)
        let socket = try await harness.socket(3)
        await harness.pass(.seconds(90))
        #expect(log.phases.last == .connected)
        #expect(socket.sent("ping").count >= 2)
        socket.fail()
        try await harness.phase(.waiting(attempt: 1, .unreachable), in: log)
    }

    @Test func retryNowSkipsTheWait() async throws {
        let harness = try ConnectionHarness(.failing(.unreachable), FakeScript())
        let log = harness.connect()
        try await harness.phase(.waiting(attempt: 1, .unreachable), in: log)
        await harness.connection.retryNow()
        try await harness.phase(.connected, in: log)
        harness.clock.advance(by: .seconds(1))
        await harness.settle()
        #expect(harness.sockets.count == 2)
    }

    // MARK: Staying connected

    @Test func missingPongReplacesTheSocket() async throws {
        let harness = try ConnectionHarness()
        let (log, socket) = try await harness.connected()
        try await harness.elapse(.seconds(25))
        try await harness.eventually("the first ping") { socket.sent("ping").count == 1 }
        try await harness.idle(socket)

        socket.change { $0.answersPings = false }
        await harness.pass(.seconds(40)) { socket.sent("ping").count == 2 }
        try #require(socket.sent("ping").count == 2)
        #expect(log.phases.last == .connected)
        await harness.pass(.seconds(15)) { log.phases.last != .connected }
        try await harness.phase(.waiting(attempt: 1, .unreachable), in: log)
        try await harness.eventually("the socket closes") { socket.isClosed }
        try await harness.elapse(.seconds(1))
        try await harness.phase(.connected, in: log)
    }

    /// Both events usually arrive together after sleep and must cause one attempt.
    @Test func wakeAndNetworkReplaceALongWait() async throws {
        let down = FakeScript.failing(.unreachable)
        let harness = try ConnectionHarness(down, down, down, down, FakeScript())
        let log = harness.connect()
        for seconds in [1, 2, 4] { try await harness.elapse(.seconds(seconds)) }
        try await harness.phase(.waiting(attempt: 4, .unreachable), in: log)
        try await harness.timer(.seconds(8))

        harness.send(.didWake, .networkAvailable)
        await harness.pass(.seconds(1))
        #expect(harness.sockets.count == 4)
        await harness.pass(.seconds(5)) { harness.sockets.count == 5 }
        try await harness.phase(.connected, in: log)
        await harness.pass(.seconds(10))
        #expect(harness.sockets.count == 5)
        #expect(log.phases.last == .connected)
    }

    @Test func wakeReplacesAConnectedSocket() async throws {
        let harness = try ConnectionHarness()
        let (log, old) = try await harness.connected()
        harness.send(.didWake)
        try await harness.elapse(.seconds(2))
        let new = try await harness.socket(2)
        try await harness.eventually("the old socket closes") { old.isClosed }
        try await harness.eventually("the home is loaded again") { log.replacements.count == 2 }
        try await harness.phase(.connected, in: log)
        #expect(new.isClosed == false)
    }

    @Test func networkEventKeepsAWorkingSocket() async throws {
        let harness = try ConnectionHarness()
        let (_, socket) = try await harness.connected()
        harness.send(.networkAvailable)
        await harness.settle()
        harness.clock.advance(by: .seconds(2))
        await harness.settle()
        #expect(socket.isClosed == false)
        #expect(harness.sockets.count == 1)
    }

    @Test func restartOfHomeAssistantReplacesAllEntitiesOnce() async throws {
        let harness = try ConnectionHarness(
            FakeScript(),
            FakeScript().with { $0.states = #"{"light.new_lamp":{"s":"off","a":{}}}"# }
        )
        let (log, socket) = try await harness.connected()
        socket.fail()
        try await harness.phase(.waiting(attempt: 1, .unreachable), in: log)
        try await harness.elapse(.seconds(1))
        try await harness.phase(.connected, in: log)
        try await harness.eventually("the new home is reported") { log.replacements.count == 2 }
        try await harness.idle(harness.socket(2))
        #expect(log.replacements.count == 2)
        #expect(log.replacements.last?.map(\.id.rawValue) == ["light.new_lamp"])
        #expect(log.changes.isEmpty)
        #expect(log.hasEnded == false)
    }

    @Test func cancellingTheStreamClosesTheSocket() async throws {
        let harness = try ConnectionHarness()
        let (_, socket) = try await harness.connected()
        harness.stopListening()
        try await harness.eventually("the socket closes") { socket.isClosed }
        try await harness.eventually("all timers end") { harness.clock.timers.isEmpty }
        #expect(harness.sockets.count == 1)
    }

    // MARK: Changes

    @Test func changesAreBatched() async throws {
        let harness = try ConnectionHarness()
        let (log, socket) = try await harness.connected()
        let subscription = try #require(socket.sent("subscribe_entities").first?.id)

        socket.deliver(Fixtures.event(id: subscription, Fixtures.brightnessChange(10)))
        try await harness.timer(.milliseconds(250))
        harness.clock.advance(by: .milliseconds(100))
        socket.deliver(Fixtures.event(id: subscription, Fixtures.brightnessChange(20)))
        socket.deliver(Fixtures.event(id: subscription, #"{"c":{"switch.pump":{"+":{"s":"on"}}}}"#))
        try await harness.idle(socket)
        #expect(log.changes.isEmpty)

        try await harness.elapse(.milliseconds(150))
        try await harness.eventually("a batch") { log.changes.isEmpty == false }
        let batch = try #require(log.changes.first)
        #expect(batch.removed.isEmpty)
        #expect(batch.entities.count == 2)
        let lamp = try #require(batch.entities.first { $0.id.rawValue == "light.desk_lamp" })
        #expect(lamp.attributes.brightness == 20)
        #expect(lamp.areaID == "office")
        #expect(batch.entities.first { $0.id.rawValue == "switch.pump" }?.state == .on)
    }

    @Test func lastChangeWinsWithinABatch() async throws {
        let harness = try ConnectionHarness()
        let (log, socket) = try await harness.connected()
        let subscription = try #require(socket.sent("subscribe_entities").first?.id)
        for event in [
            Fixtures.brightnessChange(10),
            #"{"r":["light.desk_lamp"]}"#,
            #"{"r":["switch.pump"]}"#,
            Fixtures.added(#"{"switch.pump":{"s":"on","a":{}}}"#),
        ] {
            socket.deliver(Fixtures.event(id: subscription, event))
        }
        try await harness.idle(socket)
        try await harness.elapse(.milliseconds(250))
        try await harness.eventually("a batch") { log.changes.isEmpty == false }
        let batch = try #require(log.changes.first)
        #expect(batch.entities.map(\.id.rawValue) == ["switch.pump"])
        #expect(batch.removed.map(\.rawValue) == ["light.desk_lamp"])
    }

    @Test func unknownEntitiesReadTheRegistryAtMostEveryTenSeconds() async throws {
        let harness = try ConnectionHarness()
        let (log, socket) = try await harness.connected()
        let subscription = try #require(socket.sent("subscribe_entities").first?.id)
        let request = "config/entity_registry/list_for_display"
        func add(_ id: String) async throws {
            socket.deliver(Fixtures.event(id: subscription, Fixtures.added(#"{"\#(id)":{"s":"on","a":{}}}"#)))
            try await harness.idle(socket)
        }
        // Past the first 10 s, in case the reading while connecting counts.
        harness.clock.advance(by: .seconds(10))

        try await add("light.first")
        try await harness.eventually("the registry is read again") { socket.sent(request).count == 2 }
        try await harness.elapse(.milliseconds(250))
        try await harness.eventually("the entity does not wait for it") {
            log.changes.contains { $0.entities.contains { $0.id.rawValue == "light.first" && $0.name == "First" } }
        }

        try await add("light.second")
        try await add("light.third")
        await harness.pass(.seconds(8))
        #expect(socket.sent(request).count == 2)
        await harness.pass(.seconds(5)) { socket.sent(request).count == 3 }
        await harness.pass(.seconds(12))
        #expect(socket.sent(request).count == 3)
    }

    @Test func refreshReportsTheNewRegistry() async throws {
        let harness = try ConnectionHarness()
        let (log, socket) = try await harness.connected()
        socket.change { $0.replies["config/area_registry/list"] = .result(#"[{"area_id":"office","name":"Studio"}]"#) }
        await harness.connection.refresh()
        try await harness.eventually("the new area name") { log.registries.last?.areas["office"]?.name == "Studio" }
        #expect(socket.sent("subscribe_entities").count == 1)
        #expect(harness.sockets.count == 1)
    }

    // MARK: Commands

    @Test func commandEndsWithItsOwnReply() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.replies["call_service"] = .silence })
        let (_, socket) = try await harness.connected()
        let first = harness.perform(try lampCall(.turnOn))
        try await harness.eventually("the first call") { socket.sent("call_service").count == 1 }
        let second = harness.perform(try lampCall(.turnOff))
        try await harness.eventually("the second call") { socket.sent("call_service").count == 2 }

        let ids = socket.sent("call_service").compactMap(\.id)
        try #require(ids.count == 2)
        #expect(ids[0] < ids[1])
        #expect(try json(socket.sent("call_service")[0].text) == json(HomeAssistantRequest.call(lampCall(.turnOn)).json(id: ids[0])))

        socket.deliver(Fixtures.failure(id: ids[1], code: "not_allowed"))
        #expect(try await harness.outcome(second) == .failure(.rejected(code: "not_allowed")))
        #expect(first.outcome == nil)
        socket.deliver(Fixtures.result(id: ids[0]))
        #expect(try await harness.outcome(first) == .success)
    }

    @Test func commandWithoutReplyIsUnconfirmed() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.replies["call_service"] = .silence })
        let (log, socket) = try await harness.connected()
        let pending = harness.perform(try lampCall())
        try await harness.elapse(.seconds(10))
        #expect(try await harness.outcome(pending) == .failure(.unconfirmed))
        await harness.settle()
        #expect(socket.sent("call_service").count == 1)
        #expect(log.phases.last == .connected)
    }

    @Test func lostCommandIsNotSentAgain() async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.replies["call_service"] = .silence })
        let (log, socket) = try await harness.connected()
        let pending = harness.perform(try lampCall())
        try await harness.eventually("the call") { socket.sent("call_service").count == 1 }
        socket.fail()
        #expect(try await harness.outcome(pending) == .failure(.unconfirmed))

        #expect(try await harness.outcome(harness.perform(lampCall())) == .failure(.notConnected))
        try await harness.elapse(.seconds(1))
        try await harness.phase(.connected, in: log)
        let next = try await harness.socket(2)
        try await harness.idle(next)
        #expect(next.sent("call_service").isEmpty)
    }

    // MARK: Verifying

    @Test func verifyAuthenticatesWithTheGivenTokenAndCloses() async throws {
        let harness = try ConnectionHarness()
        try await harness.connection.verify(harness.server, token: "draft-token")
        let socket = try #require(harness.sockets.first)
        #expect(harness.sockets.count == 1)
        #expect(socket.sent.map(\.text).count == 1)
        #expect(try json(socket.sent[0].text) == json(#"{"type":"auth","access_token":"draft-token"}"#))
        #expect(socket.isClosed)
        #expect(harness.tokenOrigins.isEmpty)
    }

    @Test(arguments: [
        (FakeScript().with { $0.authReply = Fixtures.authInvalid }, HomeAssistantVerificationError.tokenRejected),
        (.failing(.unreachable), .failed(.unreachable)),
        (.failing(.certificate), .failed(.certificate)),
        (FakeScript().with { $0.greeting = "<html></html>" }, .failed(.notHomeAssistant)),
    ])
    func verifyReportsTheReason(script: FakeScript, error: HomeAssistantVerificationError) async throws {
        let harness = try ConnectionHarness(script)
        await #expect(throws: error) { try await harness.connection.verify(harness.server, token: "draft-token") }
        #expect(harness.sockets.map(\.isClosed) == [true])
    }

    @Test(arguments: [false, true])
    func verifyDoesNotWaitForever(serverGreets: Bool) async throws {
        let harness = try ConnectionHarness(FakeScript().with { $0.greeting = nil; $0.authReply = nil })
        let pending = Pending { () async throws(HomeAssistantVerificationError) in
            try await harness.connection.verify(harness.server, token: "draft-token")
        }
        try await harness.eventually("a deadline or an early end") {
            harness.clock.timers.contains(.seconds(10)) || pending.outcome != nil
        }
        try #require(pending.outcome == nil, "Ended without waiting for the server")
        if serverGreets {
            harness.clock.advance(by: .seconds(4))
            try await harness.socket(1).deliver(Fixtures.authRequired)
        }
        try await harness.elapse(.seconds(10))
        #expect(try await harness.outcome(pending) == .failure(.failed(.unreachable)))
        #expect(harness.sockets.map(\.isClosed) == [true])
    }
}
