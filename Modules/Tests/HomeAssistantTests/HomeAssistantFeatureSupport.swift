import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

/// Stands in for the connection, the Keychain and the preferences. One log for all of them, so a test can
/// state the order of effects.
final class FakeHomeAssistant: Sendable {
    enum Event: Equatable, Sendable {
        case connected(origin: String, generation: UInt64)
        case disconnected(generation: UInt64)
        case retried, refreshed
        case verified(origin: String, token: String)
        case tokenSaved(String, origin: String)
        case tokenNotSaved
        case tokensDeleted
        case tokensNotDeleted
        case originStored(String?)
        case showsHiddenStored(Bool)
        case selectionStored(Set<HomeAssistantEntityID>)
    }

    struct Call: Equatable, Sendable {
        let call: HomeAssistantServiceCall
        let generation: UInt64
    }

    struct KeychainError: Error {}

    /// Holds callers until the test answers them, oldest first.
    private struct Held: Sendable {
        var isHolding = false
        var waiting: [CheckedContinuation<Result<Void, any Error>, Never>] = []
    }

    let tokens = LockIsolated<[String: String]>([:])
    let keychainFails = LockIsolated(false)
    let verificationError = LockIsolated<HomeAssistantVerificationError?>(nil)
    private let log = LockIsolated<[Event]>([])
    private let performed = LockIsolated<[Call]>([])
    private let heldCalls = LockIsolated(Held())
    private let heldVerification = LockIsolated(Held())
    private let updates = LockIsolated<(generation: UInt64, stream: AsyncStream<HomeAssistantUpdate>.Continuation)?>(nil)

    var events: [Event] { log.value }
    var calls: [Call] { performed.value }
    /// `turn_on 128`, for short expectations.
    var services: [String] {
        calls.map { [$0.call.service, $0.call.brightness.map(String.init)].compactMap(\.self).joined(separator: " ") }
    }
    var connections: [(origin: String, generation: UInt64)] {
        events.compactMap { if case let .connected(origin, generation) = $0 { (origin, generation) } else { nil } }
    }
    var disconnected: [UInt64] {
        events.compactMap { if case let .disconnected(generation) = $0 { generation } else { nil } }
    }

    /// From now on a command or verification waits for `finishCall` or `finishVerification`.
    func holdCalls() { heldCalls.withValue { $0.isHolding = true } }
    func holdVerification() { heldVerification.withValue { $0.isHolding = true } }

    func finishCall(_ error: HomeAssistantCommandError? = nil) { Self.finish(heldCalls, error) }
    func finishVerification(_ error: HomeAssistantVerificationError? = nil) { Self.finish(heldVerification, error) }

    /// Reports an event of the newest connection.
    func report(_ event: HomeAssistantUpdate.Event) {
        guard let newest = updates.value else { return }
        newest.stream.yield(HomeAssistantUpdate(generation: newest.generation, event: event))
    }

    private static func pass(_ held: LockIsolated<Held>) async throws {
        let result: Result<Void, any Error> = await withCheckedContinuation { continuation in
            let isHeld = held.withValue { held in
                if held.isHolding { held.waiting.append(continuation) }
                return held.isHolding
            }
            if !isHeld { continuation.resume(returning: .success(())) }
        }
        try result.get()
    }

    private static func finish(_ held: LockIsolated<Held>, _ error: (any Error)?) {
        let waiting = held.withValue { $0.waiting.isEmpty ? nil : $0.waiting.removeFirst() }
        waiting?.resume(returning: error.map { .failure($0) } ?? .success(()))
    }

    private func record(_ event: Event) { log.withValue { $0.append(event) } }

    func install(in dependencies: inout DependencyValues, clock: TestClock<Duration>) {
        dependencies.continuousClock = clock
        dependencies.homeAssistantClient = HomeAssistantClient(
            connect: { [self] server, generation in
                let (stream, continuation) = AsyncStream.makeStream(of: HomeAssistantUpdate.self)
                continuation.onTermination = { [self] _ in record(.disconnected(generation: generation)) }
                record(.connected(origin: server.origin, generation: generation))
                updates.setValue((generation, continuation))
                return stream
            },
            perform: { [self] call, generation in
                performed.withValue { $0.append(Call(call: call, generation: generation)) }
                try await Self.pass(heldCalls)
            },
            refresh: { [self] in record(.refreshed) },
            retryNow: { [self] in record(.retried) },
            verify: { [self] server, token in
                record(.verified(origin: server.origin, token: token))
                try await Self.pass(heldVerification)
                if let error = verificationError.value { throw error }
            }
        )
        dependencies.homeAssistantCredentialClient = HomeAssistantCredentialClient(
            token: { [self] origin in
                if keychainFails.value { throw KeychainError() }
                return tokens.value[origin]
            },
            save: { [self] token, origin in
                if keychainFails.value {
                    record(.tokenNotSaved)
                    throw KeychainError()
                }
                tokens.setValue([origin: token])
                record(.tokenSaved(token, origin: origin))
            },
            deleteAll: { [self] in
                if keychainFails.value {
                    record(.tokensNotDeleted)
                    throw KeychainError()
                }
                tokens.setValue([:])
                record(.tokensDeleted)
            }
        )
        dependencies.homeAssistantSettingsClient = HomeAssistantSettingsClient(
            serverOrigin: { nil },
            setServerOrigin: { [self] in record(.originStored($0)) },
            showsHidden: { false },
            setShowsHidden: { [self] in record(.showsHiddenStored($0)) },
            selectedEntities: { [] },
            setSelectedEntities: { [self] in record(.selectionStored($0)) }
        )
    }
}

/// Yields until the condition holds. The deadline only bounds a failing test; nothing sleeps.
@MainActor
@discardableResult
func reached(
    _ what: Comment, sourceLocation: SourceLocation = #_sourceLocation, _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    var holds = condition()
    while !holds, ContinuousClock.now < deadline {
        await Task.yield()
        holds = condition()
    }
    #expect(holds, what, sourceLocation: sourceLocation)
    return holds
}

/// Lets queued work run, so that a test can state that something did not happen.
@MainActor
func letWorkRun(_ clock: TestClock<Duration>) async {
    for _ in 0..<5 { await clock.advance(by: .zero) }
}

func server(_ address: String) throws -> HomeAssistantServer {
    try HomeAssistantServer.parse(address)
}
