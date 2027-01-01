import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import AppFeature

/// The relay over a real loopback connection, with an invented Home Assistant.
@Suite(.timeLimit(.minutes(1)))
struct RemoteHomeAssistantSessionTests {
    private static let code = "ABCDEFGH2345"
    private static let snapshotID = UUID()

    /// Records what the session asks for.
    private final class FakeService: Sendable {
        struct State {
            var subscriptions: [RemoteHomeAssistantSubscription] = []
            var peers: Set<UUID> = []
            var unsubscribed = 0
            var commands: [RemoteHomeAssistantCommand] = []
            /// Subscriptions whose snapshot was handed out.
            var delivered: Set<UUID?> = []
            var readers = 0
            var mostReaders = 0
            /// Sent with every snapshot.
            var entities: [RemoteHomeAssistantEntity] = []
            var isHolding = false
            var held: [CheckedContinuation<Void, Never>] = []
        }

        let state = LockIsolated(State())

        var service: RemoteHomeAssistantService {
            .init(
                subscribe: { [state] peer, subscription in
                    state.withValue { $0.subscriptions.append(subscription); $0.peers.insert(peer) }
                },
                unsubscribe: { [state] _ in state.withValue { $0.unsubscribed += 1 } },
                nextSnapshot: { [state] _ in
                    let (subscription, isFirst) = state.withValue { state in
                        state.readers += 1
                        state.mostReaders = max(state.mostReaders, state.readers)
                        return (state.subscriptions.last, state.delivered.insert(state.subscriptions.last?.id).inserted)
                    }
                    defer { state.withValue { $0.readers -= 1 } }
                    if isFirst, let subscription {
                        let entities = state.value.entities
                        return .init(subscriptionID: subscription.id, status: .connected, entities: entities)
                    }
                    try? await Task.sleep(for: .seconds(600))
                    return nil
                },
                submit: { [state] _, command in
                    state.withValue { $0.commands.append(command) }
                    return Task {
                        await withCheckedContinuation { continuation in
                            let isHeld = state.withValue { state in
                                if state.isHolding { state.held.append(continuation) }
                                return state.isHolding
                            }
                            if !isHeld { continuation.resume() }
                        }
                        return .init(requestID: command.requestID, failure: .rejected)
                    }
                }
            )
        }

        func finishAll() {
            let held = state.withValue { state in
                defer { state.held = [] }
                state.isHolding = false
                return state.held
            }
            for continuation in held { continuation.resume() }
        }
    }

    private static func connect(
        _ service: RemoteHomeAssistantService, version: RemoteProtocolVersion = .init(major: 1, minor: 16)
    ) async throws -> (RemoteHost, RemoteHostTestClient) {
        let router = await MainActor.run { RemoteCommandRouter(resolveBuiltIn: { _ in nil }) }
        let host = RemoteHost.testing(catalog: [], router: router, pairingCode: code, homeAssistant: service)
        return (host, try await client(of: host, version: version))
    }

    private static func client(
        of host: RemoteHost, version: RemoteProtocolVersion = .init(major: 1, minor: 16)
    ) async throws -> RemoteHostTestClient {
        let endpoint = try await host.startForTesting(port: 0)
        let client = try await RemoteHostTestClient.connect(to: endpoint, version: version)
        try await client.pair(code: code)
        return client
    }

    private static func command(_ action: RemoteHomeAssistantCommand.Action = .turnOn) -> RemoteHomeAssistantCommand {
        .init(requestID: UUID(), entityID: "light.lamp", action: action)
    }

    /// For what happens after the other side has gone.
    private func wait(_ condition: @Sendable () async -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        var holds = await condition()
        while !holds, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
            holds = await condition()
        }
        #expect(holds)
    }

    // MARK: - Subscription

    @Test func everyScopeIsAnsweredByOneReader() async throws {
        let fake = FakeService()
        let (host, client) = try await Self.connect(fake.service)
        defer { Task { await host.stop() } }
        let subscriptions = [
            RemoteHomeAssistantSubscription(id: UUID(), scope: .all), .init(id: UUID(), scope: .entities(["light.a"])),
            .init(id: UUID(), scope: .all(and: ["light.a"])),
        ]
        for subscription in subscriptions {
            try await client.sendMessage(.homeAssistantSubscriptionUpdate(subscription))
            #expect(try await client.nextMessage() == .homeAssistantSnapshot(
                .init(subscriptionID: subscription.id, status: .connected, entities: [])
            ))
        }
        fake.state.withValue {
            #expect($0.subscriptions == subscriptions)
            #expect($0.peers.count == 1)
            #expect($0.mostReaders == 1)
            #expect($0.unsubscribed == 0)
        }

        try await client.sendMessage(.homeAssistantSubscriptionUpdate(.init(id: UUID(), scope: .none)))
        try await client.sendMessage(.ping(1))
        #expect(try await client.nextMessage() == .pong(1))
        fake.state.withValue {
            #expect($0.subscriptions.count == 3)
            #expect($0.unsubscribed == 1)
            #expect($0.readers == 0)
        }
        await client.close()
    }

    @Test(arguments: [true, false])
    func theEndOfTheSessionEndsTheSubscription(isMacStopping: Bool) async throws {
        let fake = FakeService()
        let (host, client) = try await Self.connect(fake.service)
        try await client.sendMessage(.homeAssistantSubscriptionUpdate(.init(id: UUID(), scope: .all)))
        _ = try await client.nextMessage()
        if isMacStopping { await host.stop() } else { await client.close() }
        await wait { fake.state.value.unsubscribed > 0 && fake.state.value.readers == 0 }
        await client.close()
        await host.stop()
    }

    /// Through the real provider: whatever the order of subscribing and closing, no host stays.
    @Test func noHostStaysBehind() async throws {
        let fixture = try await RemoteHomeAssistantFixture(ticked: ["light.lamp"], interval: .milliseconds(10))
        let service = RemoteHomeAssistantService(provider: { fixture.provider })
        for round in 0..<6 {
            let (host, client) = try await Self.connect(service)
            try await client.sendMessage(.homeAssistantSubscriptionUpdate(.init(id: UUID(), scope: .all)))
            if round % 2 == 0 {
                guard case .homeAssistantSnapshot = try await client.nextMessage() else {
                    Issue.record("Expected a snapshot")
                    return
                }
                #expect(await fixture.store.hosts.count == 1)
            }
            if round % 3 == 0 { await host.stop() } else { await client.close() }
            // First the end of the session: before the subscription arrives there is no host either.
            await wait { await host.authenticatedSessionCountForTesting() == 0 }
            await wait { await fixture.store.hosts.isEmpty }
            await client.close()
            await host.stop()
        }
        // A subscription that arrived last would show up now.
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fixture.store.hosts.isEmpty)
    }

    // MARK: - A phone that does not read

    /// Changes the scope until the connection takes no more snapshots.
    /// - Returns: Whether that happened. Otherwise every scope put another snapshot into the connection.
    private func stall(_ client: RemoteHostTestClient, _ fake: FakeService) async throws -> Bool {
        let text = String(repeating: "漢", count: 200)
        fake.state.withValue {
            $0.entities = (0..<500).map {
                .init(
                    id: "light.l\($0)", name: text, state: text, section: text, device: text, symbol: "a",
                    control: .toggle, isSelected: true, canOperate: true
                )
            }
        }
        for _ in 0..<40 {
            let id = UUID()
            try await client.sendMessage(.homeAssistantSubscriptionUpdate(.init(id: id, scope: .all)))
            let deadline = ContinuousClock.now.advanced(by: .milliseconds(500))
            while !fake.state.value.delivered.contains(id) {
                guard ContinuousClock.now < deadline else { return true }
                try await Task.sleep(for: .milliseconds(2))
            }
        }
        return false
    }

    /// A cancelled send returns at once, but its frame stays in the connection.
    @Test func changingTheScopeQueuesNoSnapshotsAndBlocksNoMessage() async throws {
        let fake = FakeService()
        let (host, client) = try await Self.connect(fake.service)
        #expect(try await stall(client, fake))
        let last = RemoteHomeAssistantSubscription(id: UUID(), scope: .entities(["light.a"]))
        try await client.sendMessage(.homeAssistantSubscriptionUpdate(.init(id: UUID(), scope: .none)))
        try await client.sendMessage(.homeAssistantSubscriptionUpdate(last))
        try await client.sendMessage(.homeAssistantCommand(Self.command()))
        await wait { fake.state.value.subscriptions.last == last && fake.state.value.commands.count == 1 }
        #expect(fake.state.value.delivered.contains(last.id) == false)

        // Once the phone reads again, it gets the newest scope.
        var isAnswered = false
        while !isAnswered {
            if case let .homeAssistantSnapshot(snapshot) = try await client.nextMessage() {
                isAnswered = snapshot.subscriptionID == last.id
            }
        }
        #expect(fake.state.value.mostReaders == 1)
        await client.close()
        await host.stop()
    }

    /// Otherwise results that nobody reads would pile up without a limit.
    @Test func aResultThatIsNotSentYetCountsAsWaiting() async throws {
        let fake = FakeService()
        let (host, client) = try await Self.connect(fake.service)
        #expect(try await stall(client, fake))
        for _ in 0..<60 { try await client.sendMessage(.homeAssistantCommand(Self.command())) }
        await wait { fake.state.value.commands.count >= 32 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(fake.state.value.commands.count == 32)
        // Neither side waits for the other at the end.
        await host.stop()
        await wait { fake.state.value.readers == 0 && fake.state.value.unsubscribed > 0 }
        await client.close()
    }

    // MARK: - Commands

    @Test func commandsKeepTheirOrderAndGetOneResultEach() async throws {
        let fake = FakeService()
        let (host, client) = try await Self.connect(fake.service)
        defer { Task { await host.stop() } }
        let commands = (0..<20).map { Self.command(.setBrightness(percent: $0, isFinal: $0 == 19)) }
        for command in commands { try await client.sendMessage(.homeAssistantCommand(command)) }
        var answered: [UUID] = []
        for _ in commands {
            guard case let .homeAssistantCommandResult(result) = try await client.nextMessage() else {
                Issue.record("Expected a result")
                return
            }
            #expect(result.failure == .rejected)
            answered.append(result.requestID)
        }
        #expect(Set(answered) == Set(commands.map(\.requestID)))
        #expect(fake.state.value.commands == commands)
        // A failure keeps the session open, and nothing else was waiting to be sent.
        try await client.sendMessage(.ping(2))
        #expect(try await client.nextMessage() == .pong(2))
        await client.close()
    }

    @Test func aSlowHomeAssistantBlocksNoOtherMessage() async throws {
        let fake = FakeService()
        fake.state.withValue { $0.isHolding = true }
        let (host, client) = try await Self.connect(fake.service)
        defer { Task { await host.stop() } }
        let command = Self.command()
        try await client.sendMessage(.homeAssistantCommand(command))
        try await client.sendMessage(.ping(3))
        #expect(try await client.nextMessage() == .pong(3))
        fake.finishAll()
        #expect(try await client.nextMessage() == .homeAssistantCommandResult(
            .init(requestID: command.requestID, failure: .rejected)
        ))
        await client.close()
    }

    @Test func tooManyWaitingCommandsAreRefusedAtOnce() async throws {
        let fake = FakeService()
        fake.state.withValue { $0.isHolding = true }
        let (host, client) = try await Self.connect(fake.service)
        defer { Task { await host.stop() } }
        for _ in 0..<32 { try await client.sendMessage(.homeAssistantCommand(Self.command())) }
        let extra = Self.command()
        try await client.sendMessage(.homeAssistantCommand(extra))
        #expect(try await client.nextMessage() == .homeAssistantCommandResult(
            .init(requestID: extra.requestID, failure: .rejected)
        ))
        #expect(fake.state.value.commands.count == 32)
        fake.finishAll()
        for _ in 0..<32 { _ = try await client.nextMessage() }
        // There is room again.
        let next = Self.command()
        try await client.sendMessage(.homeAssistantCommand(next))
        #expect(try await client.nextMessage() == .homeAssistantCommandResult(
            .init(requestID: next.requestID, failure: .rejected)
        ))
        await client.close()
    }

    @Test func aResultAfterTheEndOfTheSessionIsDropped() async throws {
        let fake = FakeService()
        fake.state.withValue { $0.isHolding = true }
        let (host, client) = try await Self.connect(fake.service)
        try await client.sendMessage(.homeAssistantCommand(Self.command()))
        await wait { fake.state.value.held.count == 1 }
        await client.close()
        await wait { fake.state.value.unsubscribed > 0 }

        // The next session of the same Mac hears nothing of it.
        let second = try await Self.client(of: host)
        fake.finishAll()
        try await second.sendMessage(.ping(4))
        #expect(try await second.nextMessage() == .pong(4))
        await second.close()
        await host.stop()
    }

    // MARK: - Older phones

    @Test(arguments: [
        RemoteMessage.homeAssistantSubscriptionUpdate(.init(id: snapshotID, scope: .all)),
        .homeAssistantCommand(.init(requestID: snapshotID, entityID: "light.lamp", action: .turnOn)),
    ])
    func aMessageFromAnOlderPeerClosesTheSession(message: RemoteMessage) async throws {
        let fake = FakeService()
        let (host, client) = try await Self.connect(fake.service, version: .init(major: 1, minor: 15))
        defer { Task { await host.stop() } }
        try await client.sendMessage(message)
        await #expect(throws: (any Error).self) { _ = try await client.nextMessage() }
        #expect(fake.state.value.subscriptions.isEmpty)
        #expect(fake.state.value.commands.isEmpty)
        await client.close()
    }

    /// These go from the Mac to the phone.
    @Test(arguments: [
        RemoteMessage.homeAssistantSnapshot(.init(subscriptionID: snapshotID, status: .connected, entities: [])),
        .homeAssistantCommandResult(.init(requestID: snapshotID, failure: nil)),
    ])
    func whatOnlyTheMacSendsIsNotAccepted(message: RemoteMessage) async throws {
        let (host, client) = try await Self.connect(FakeService().service)
        defer { Task { await host.stop() } }
        // Proves that the message arrives.
        try await client.sendMessage(.ping(5))
        #expect(try await client.nextMessage() == .pong(5))
        try await client.sendMessage(message)
        await #expect(throws: (any Error).self) { _ = try await client.nextMessage() }
        await client.close()
    }
}
