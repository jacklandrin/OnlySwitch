import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

/// A clock that only moves when a test says so.
final class ManualClock: Clock, Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration = .zero
        func advanced(by duration: Duration) -> Self { Self(offset: offset + duration) }
        func duration(to other: Self) -> Duration { other.offset - offset }
        static func < (lhs: Self, rhs: Self) -> Bool { lhs.offset < rhs.offset }
    }

    private struct Sleeper {
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant()
        var sleepers: [UUID: Sleeper] = [:]
    }

    private let state = LockIsolated(State())

    var now: Instant { state.withValue { $0.now } }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let result: Result<Void, any Error>? = state.withValue { state in
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if deadline <= state.now { return .success(()) }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    return nil
                }
                if let result { continuation.resume(with: result) }
            }
        } onCancel: {
            state.withValue { $0.sleepers.removeValue(forKey: id) }?.continuation.resume(throwing: CancellationError())
        }
    }

    /// The remaining times of everything that sleeps, shortest first.
    var timers: [Duration] {
        state.withValue { state in state.sleepers.values.map { state.now.duration(to: $0.deadline) }.sorted() }
    }

    func advance(by duration: Duration) {
        let due = state.withValue { state in
            state.now = state.now.advanced(by: duration)
            let due = state.sleepers.filter { $0.value.deadline <= state.now }
            for id in due.keys { state.sleepers.removeValue(forKey: id) }
            return due.values.sorted { $0.deadline < $1.deadline }
        }
        for sleeper in due { sleeper.continuation.resume() }
    }
}

/// How the fake server behaves on one connection. The default is a small, healthy home.
struct FakeScript: Sendable, CustomTestStringConvertible {
    enum Reply: Sendable {
        case result(String)
        case failure
        case silence
    }

    var greeting: String? = Fixtures.authRequired
    var authReply: String? = Fixtures.authOK
    var replies: [String: Reply] = [
        "config/entity_registry/list_for_display": .result(Fixtures.entityRegistry),
        "config/device_registry/list": .result(Fixtures.deviceRegistry),
        "config/area_registry/list": .result(Fixtures.areaRegistry),
    ]
    var answersPings = true
    /// The `a` event after the subscription; `nil` for an empty installation.
    var states: String? = Fixtures.initialStates
    /// Sends the subscription result and the first event in one frame.
    var coalesces = false
    /// Every call on the socket throws this.
    var failure: HomeAssistantFailure?

    /// Only what differs from the default, so that failed cases stay readable.
    var testDescription: String {
        let silent = replies.compactMap { type, reply in
            switch reply {
            case .result: nil
            case .failure: "\(type) fails"
            case .silence: "\(type) is silent"
            }
        } as [String]
        return "greeting: \(greeting ?? "none"), auth: \(authReply ?? "none"), "
            + "failure: \(failure.map { "\($0)" } ?? "none"), \(silent.sorted().joined(separator: ", "))"
    }

    static func failing(_ failure: HomeAssistantFailure) -> Self {
        var script = Self()
        script.failure = failure
        return script
    }

    func with(_ change: (inout Self) -> Void) -> Self {
        var copy = self
        change(&copy)
        return copy
    }

    fileprivate func frames(for message: SentMessage) -> [String] {
        if message.type == "auth" { return [authReply].compactMap(\.self) }
        guard let id = message.id else { return [] }
        if message.type == "ping" { return answersPings ? [Fixtures.pong(id: id)] : [] }
        switch replies[message.type] ?? .result("null") {
        case .silence: return []
        case .failure: return [Fixtures.failure(id: id)]
        case let .result(payload):
            var frames = [Fixtures.result(id: id, payload)]
            if message.type == "subscribe_entities", let states {
                frames.append(Fixtures.event(id: id, Fixtures.added(states)))
            }
            return coalesces ? ["[\(frames.joined(separator: ","))]"] : frames
        }
    }
}

struct SentMessage: Sendable {
    let text: String
    let type: String
    let id: Int?

    init(_ text: String) {
        let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
        self.text = text
        type = object?["type"] as? String ?? "invalid"
        id = object?["id"] as? Int
    }
}

/// A scripted server end. It answers while the message is sent, so nothing depends on timing.
final class FakeSocket: HomeAssistantSocket {
    private struct State {
        var script: FakeScript
        var sent: [SentMessage] = []
        var inbox: [Data] = []
        var receivers: [UUID: CheckedContinuation<Data, any Error>] = [:]
        var failure: HomeAssistantFailure?
        var isClosed = false
    }

    let url: URL
    private let state: LockIsolated<State>

    init(url: URL, script: FakeScript) {
        self.url = url
        state = LockIsolated(State(
            script: script,
            inbox: script.greeting.map { [Data($0.utf8)] } ?? [],
            failure: script.failure
        ))
    }

    var sent: [SentMessage] { state.withValue { $0.sent } }
    var isClosed: Bool { state.withValue { $0.isClosed } }
    /// Every delivered frame was handled and the connection waits for the next one.
    var isIdle: Bool { state.withValue { $0.inbox.isEmpty && $0.receivers.isEmpty == false } }

    func sent(_ type: String) -> [SentMessage] { sent.filter { $0.type == type } }

    func change(_ change: @Sendable (inout FakeScript) -> Void) {
        state.withValue { change(&$0.script) }
    }

    func deliver(_ frame: String) {
        let data = Data(frame.utf8)
        let receiver = state.withValue { state in
            let receiver = state.receivers.first
            if let receiver { state.receivers.removeValue(forKey: receiver.key) } else { state.inbox.append(data) }
            return receiver?.value
        }
        receiver?.resume(returning: data)
    }

    /// The connection breaks from the outside.
    func fail(_ failure: HomeAssistantFailure = .unreachable) {
        end { $0.failure = failure }
    }

    func send(_ text: String) async throws {
        let message = SentMessage(text)
        let frames = try state.withValue { state in
            if let error = Self.error(state) { throw error }
            state.sent.append(message)
            return state.script.frames(for: message)
        }
        frames.forEach(deliver)
    }

    func receive() async throws -> Data {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let result: Result<Data, any Error>? = state.withValue { state in
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if let error = Self.error(state) { return .failure(error) }
                    if state.inbox.isEmpty == false { return .success(state.inbox.removeFirst()) }
                    state.receivers[id] = continuation
                    return nil
                }
                if let result { continuation.resume(with: result) }
            }
        } onCancel: {
            state.withValue { $0.receivers.removeValue(forKey: id) }?.resume(throwing: CancellationError())
        }
    }

    func close() async {
        end { $0.isClosed = true }
    }

    private func end(_ change: @Sendable (inout State) -> Void) {
        let (receivers, error) = state.withValue { state in
            change(&state)
            defer { state.receivers = [:] }
            return (Array(state.receivers.values), Self.error(state) ?? .unreachable)
        }
        for receiver in receivers { receiver.resume(throwing: error) }
    }

    private static func error(_ state: State) -> HomeAssistantFailure? {
        state.failure ?? (state.isClosed ? .unreachable : nil)
    }
}

/// Everything one `connect` call reported.
final class UpdateLog: Sendable {
    fileprivate let recorded = LockIsolated<[HomeAssistantUpdate]>([])
    fileprivate let ended = LockIsolated(false)

    var updates: [HomeAssistantUpdate] { recorded.value }
    var hasEnded: Bool { ended.value }
    var phases: [HomeAssistantPhase] {
        updates.compactMap { if case let .phase(phase) = $0.event { phase } else { nil } }
    }
    var replacements: [[HomeAssistantEntity]] {
        updates.compactMap { if case let .replaced(entities) = $0.event { entities } else { nil } }
    }
    var registries: [HomeAssistantRegistry] {
        updates.compactMap { if case let .registry(registry) = $0.event { registry } else { nil } }
    }
    var changes: [(entities: [HomeAssistantEntity], removed: [HomeAssistantEntityID])] {
        updates.compactMap { if case let .changed(entities, removed) = $0.event { (entities, removed) } else { nil } }
    }
}

/// The result of an operation that runs beside the test.
final class Pending<Failure: Error & Equatable>: Sendable {
    enum Outcome: Equatable, Sendable { case success, failure(Failure) }

    private let result = LockIsolated<Outcome?>(nil)
    var outcome: Outcome? { result.value }

    init(_ operation: @escaping @Sendable () async throws(Failure) -> Void) {
        Task { [result] in
            do throws(Failure) {
                try await operation()
                result.setValue(.success)
            } catch {
                result.setValue(.failure(error))
            }
        }
    }
}

struct NeverHappened: Error, CustomStringConvertible {
    let description: String
}

/// A connection with a fake server, a manual clock and manual system events.
final class ConnectionHarness: Sendable {
    static let token = "secret-token"

    let clock = ManualClock()
    let connection: HomeAssistantConnection
    let server: HomeAssistantServer
    private let openedSockets = LockIsolated<[FakeSocket]>([])
    private let requestedOrigins = LockIsolated<[String]>([])
    private let eventContinuations = LockIsolated<[AsyncStream<HomeAssistantSystemEventsClient.Event>.Continuation]>([])
    private let logs = LockIsolated<[(log: UpdateLog, task: Task<Void, Never>)]>([])

    /// Each connection uses the next script; the last one is repeated.
    init(
        _ scripts: FakeScript...,
        token: @escaping @Sendable (_ origin: String) async throws -> String? = { _ in ConnectionHarness.token }
    ) throws {
        server = try HomeAssistantServer.parse("http://ha.example:8123")
        let remaining = LockIsolated(scripts.isEmpty ? [FakeScript()] : scripts)
        connection = HomeAssistantConnection(environment: .init(
            makeSocket: { [openedSockets] url in
                let script = remaining.withValue { $0.count > 1 ? $0.removeFirst() : $0[0] }
                let socket = FakeSocket(url: url, script: script)
                openedSockets.withValue { $0.append(socket) }
                return socket
            },
            token: { [requestedOrigins] origin in
                requestedOrigins.withValue { $0.append(origin) }
                return try await token(origin)
            },
            systemEvents: HomeAssistantSystemEventsClient(events: { [eventContinuations] in
                let (stream, continuation) = AsyncStream<HomeAssistantSystemEventsClient.Event>.makeStream()
                eventContinuations.withValue { $0.append(continuation) }
                return stream
            }),
            clock: clock,
            jitter: { 0 }
        ))
    }

    deinit {
        logs.withValue { $0.forEach { $0.task.cancel() } }
    }

    var sockets: [FakeSocket] { openedSockets.value }
    var tokenOrigins: [String] { requestedOrigins.value }

    func connect(to server: HomeAssistantServer? = nil, generation: UInt64 = 1) -> UpdateLog {
        let stream = connection.connect(to: server ?? self.server, generation: generation)
        let log = UpdateLog()
        let task = Task {
            for await update in stream { log.recorded.withValue { $0.append(update) } }
            log.ended.setValue(true)
        }
        logs.withValue { $0.append((log, task)) }
        return log
    }

    /// Connects and waits until the connection is up and quiet.
    func connected() async throws -> (log: UpdateLog, socket: FakeSocket) {
        let log = connect()
        try await phase(.connected, in: log)
        try await eventually("all entities are reported") { log.replacements.count == 1 }
        let socket = try await self.socket(1)
        try await idle(socket)
        // Moves away from the start, so timers of the connection phase cannot pass for later ones.
        try await timer(.seconds(30))
        clock.advance(by: .seconds(5))
        return (log, socket)
    }

    func stopListening() {
        logs.withValue { $0.forEach { $0.task.cancel() } }
    }

    func perform(_ call: HomeAssistantServiceCall, generation: UInt64 = 1) -> Pending<HomeAssistantCommandError> {
        Pending { [connection] () async throws(HomeAssistantCommandError) in
            try await connection.perform(call, generation: generation)
        }
    }

    func send(_ events: HomeAssistantSystemEventsClient.Event...) {
        for event in events { eventContinuations.withValue { $0.forEach { $0.yield(event) } } }
    }

    // MARK: Waiting

    /// Waits for something that other tasks do. Real time only limits how long a failure takes.
    func eventually(_ what: String, _ condition: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(10)
        while condition() == false {
            // Without a socket, an ended stream means that nothing can happen any more.
            let isHopeless = sockets.isEmpty && logs.value.contains { $0.log.hasEnded }
            if isHopeless || ContinuousClock.now > limit { throw NeverHappened(description: "Never happened: \(what)") }
            await Task.yield()
        }
    }

    /// Gives work that should not happen the chance to happen.
    func settle() async {
        for _ in 0..<500 { await Task.yield() }
    }

    func phase(_ phase: HomeAssistantPhase, in log: UpdateLog) async throws {
        try await eventually("\(phase) after \(log.phases)") { log.phases.last == phase }
    }

    /// The socket of the n-th attempt, counted from 1.
    func socket(_ number: Int) async throws -> FakeSocket {
        try await eventually("connection attempt \(number)") { sockets.count >= number }
        return sockets[number - 1]
    }

    func idle(_ socket: FakeSocket) async throws {
        try await eventually("every frame is handled") { socket.isIdle }
    }

    func timer(_ duration: Duration) async throws {
        try await eventually("a timer with \(duration) left") { clock.timers.contains(duration) }
    }

    /// Lets time pass in steps of a second, with a pause for the work each step causes. For situations in
    /// which several timers run, where `elapse` could not tell them apart.
    func pass(_ limit: Duration, until condition: () -> Bool = { false }) async {
        for _ in 0..<Int(limit / .seconds(1)) {
            await settle()
            if condition() { return }
            clock.advance(by: .seconds(1))
        }
        await settle()
    }

    /// Waits until a timer has exactly this time left, then lets the time pass.
    /// Only for a time that no other timer has left at this moment.
    func elapse(_ duration: Duration) async throws {
        try await timer(duration)
        clock.advance(by: duration)
    }

    func outcome<Failure>(_ pending: Pending<Failure>) async throws -> Pending<Failure>.Outcome {
        try await eventually("the operation ends") { pending.outcome != nil }
        return try #require(pending.outcome)
    }
}
