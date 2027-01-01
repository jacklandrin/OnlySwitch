import ComposableArchitecture
import Foundation
@testable import HomeAssistant
import RemoteCore
import Testing
@testable import AppFeature

func haID(_ text: String) throws -> HomeAssistantEntityID { try #require(HomeAssistantEntityID(text)) }

func haEntity(
    _ id: String, _ name: String = "Name", state: HomeAssistantStateValue = .off, raw: Int? = nil,
    area: String? = nil, device: String? = nil, hidden: Bool = false
) throws -> HomeAssistantEntity {
    HomeAssistantEntity(
        id: try haID(id), name: name, state: state,
        // A light named "plain" cannot be dimmed.
        attributes: .init(brightness: raw, supportedColorModes: id.hasSuffix("plain") ? ["onoff"] : ["brightness"]),
        areaID: area, deviceID: device, isHiddenByDefault: hidden
    )
}

/// Yields until the condition holds, without letting a test clock advance. The deadline only bounds a failing test.
@MainActor
func eventually(sourceLocation: SourceLocation = #_sourceLocation, _ condition: @MainActor () -> Bool) async {
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while !condition(), ContinuousClock.now < deadline { await Task.yield() }
    #expect(condition(), sourceLocation: sourceLocation)
}

/// A session with an invented Home Assistant: no Keychain, no preferences and no network.
@MainActor
final class RemoteHomeAssistantFixture {
    nonisolated static let origin = "https://secret-house.example:8123"

    /// For the session of the Mac: drafts, throttling and the 30 s after the last host.
    let sessionClock = TestClock()
    /// For the interval between two snapshots.
    let clock = TestClock()
    let store: StoreOf<HomeAssistantFeature>
    let provider: RemoteHomeAssistantProvider
    private let performed = LockIsolated<[String]>([])
    private let held = LockIsolated<(isHolding: Bool, calls: [CheckedContinuation<HomeAssistantCommandError?, Never>])>((false, []))

    /// What was sent to Home Assistant, such as `light.lamp turn_on 128`.
    var calls: [String] { performed.value }

    /// - Parameter interval: With a value the provider runs on the real clock.
    init(ticked: [String] = [], isConfigured: Bool = true, interval: Duration? = nil) throws {
        let state = HomeAssistantFeature.State(
            server: isConfigured ? try HomeAssistantServer.parse(Self.origin) : nil,
            selected: Set(try ticked.map(haID))
        )
        store = Store(initialState: state) {
            HomeAssistantFeature()
        } withDependencies: { [performed, held, sessionClock] in
            $0.continuousClock = sessionClock
            $0.homeAssistantCredentialClient = .liveValue
            $0.homeAssistantSettingsClient = .liveValue
            $0.homeAssistantClient = HomeAssistantClient(
                connect: { _, _ in AsyncStream { _ in } },
                perform: { call, _ in
                    let text = [call.entityID.rawValue, call.service, call.brightness.map(String.init)]
                        .compactMap(\.self).joined(separator: " ")
                    let error: HomeAssistantCommandError? = await withCheckedContinuation { continuation in
                        let isHeld = held.withValue { held in
                            if held.isHolding { held.calls.append(continuation) }
                            return held.isHolding
                        }
                        performed.withValue { $0.append(text) }
                        if !isHeld { continuation.resume(returning: nil) }
                    }
                    if let error { throw error }
                },
                refresh: {}, retryNow: {}, verify: { _, _ in }
            )
        }
        provider = if let interval {
            RemoteHomeAssistantProvider(store: store, interval: interval)
        } else {
            RemoteHomeAssistantProvider(store: store, clock: clock)
        }
    }

    /// From now on calls wait for `finishCall`.
    func holdCalls() { held.withValue { $0.isHolding = true } }

    func finishCall(_ error: HomeAssistantCommandError? = nil, newest: Bool = false) {
        let call = held.withValue { held in
            held.calls.isEmpty ? nil : newest ? held.calls.removeLast() : held.calls.removeFirst()
        }
        call?.resume(returning: error)
    }

    // MARK: - Home Assistant

    func report(_ event: HomeAssistantUpdate.Event) {
        store.send(.update(.init(generation: store.generation, event: event)))
    }

    /// Opens the connection as a view of the Mac does, and delivers the entities.
    func connect(_ entities: [HomeAssistantEntity], registry: HomeAssistantRegistry? = nil) {
        store.send(.appeared(hostID: UUID()))
        deliver(entities, registry: registry)
    }

    func deliver(_ entities: [HomeAssistantEntity], registry: HomeAssistantRegistry? = nil) {
        if let registry { report(.registry(registry)) }
        report(.replaced(entities))
        report(.phase(.connected))
    }

    func change(_ entities: HomeAssistantEntity...) { report(.changed(entities, removed: [])) }

    // MARK: - Time

    /// Lets intervals pass until the condition holds.
    func pass(
        until condition: @MainActor () -> Bool, _ comment: Comment? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline {
            await drainMainActor()
            if condition() { return }
            await clock.advance(by: .milliseconds(500))
        }
        #expect(condition(), comment, sourceLocation: sourceLocation)
    }

    /// Enough time for a snapshot, if there is something to send.
    func passIdleTime() async {
        for _ in 0..<3 {
            await drainMainActor()
            await clock.advance(by: .milliseconds(500))
        }
        await drainMainActor()
    }
}

/// A subscribed phone that reads as fast as it can.
@MainActor
final class RemoteHomeAssistantPhone {
    let id = UUID()
    private(set) var snapshots: [RemoteHomeAssistantSnapshot] = []
    private(set) var hasEnded = false
    private var reader: Task<Void, Never>?
    private let provider: RemoteHomeAssistantProvider

    init(_ provider: RemoteHomeAssistantProvider) { self.provider = provider }

    /// As the session does it: first the old reader ends, then the scope changes.
    @discardableResult
    func subscribe(_ scope: RemoteHomeAssistantScope) async -> UUID {
        await stopReading()
        let subscription = RemoteHomeAssistantSubscription(id: UUID(), scope: scope)
        provider.subscribe(peerID: id, subscription)
        read()
        return subscription.id
    }

    func read() {
        hasEnded = false
        reader = Task { [weak self, provider, id] in
            while let snapshot = await provider.nextSnapshot(peerID: id) { self?.snapshots.append(snapshot) }
            self?.hasEnded = true
        }
    }

    func stopReading() async {
        reader?.cancel()
        await reader?.value
        reader = nil
    }

    func shown(_ entityID: String) -> RemoteHomeAssistantEntity? {
        snapshots.last?.entities.first { $0.id == entityID }
    }

    /// The results in the order they arrive.
    private(set) var results: [RemoteHomeAssistantCommandResult] = []

    @discardableResult
    func send(_ action: RemoteHomeAssistantCommand.Action, to entityID: String) -> UUID {
        let command = RemoteHomeAssistantCommand(requestID: UUID(), entityID: entityID, action: action)
        let reply = provider.submit(command, peerID: id)
        Task { [weak self] in
            let result = await reply.value
            self?.results.append(result)
        }
        return command.requestID
    }
}
