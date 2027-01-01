import Foundation

extension HomeAssistantConnection {
    /// Why an attempt ended.
    enum AttemptEnd {
        /// Tried again after a delay.
        case retry(HomeAssistantFailure)
        /// Only the user starts the next attempt.
        case stop(HomeAssistantFailure)
        case needsToken, authenticationFailed
        /// Replaced by a new attempt at once.
        case replace
        case cancelled
    }

    enum Stage {
        case greeting, authenticating, loading, connected
    }

    enum TimerID: Hashable {
        case deadline, emptyHome, batch, stable, ping, pong, wake, registryCooldown
        case call(Int)
    }

    enum RequestKind {
        case entityRegistry, deviceRegistry, areaRegistry, subscription
    }

    /// The state of one socket. Confined to the actor.
    final class Attempt {
        let id = UUID()
        let socket: any HomeAssistantSocket
        /// Messages leave in the order of their ids, which Home Assistant requires.
        let outbox: AsyncStream<String>.Continuation
        var writer: Task<Void, Never>?
        var stage = Stage.greeting
        var end: AttemptEnd?
        var timers: [TimerID: Task<Void, Never>] = [:]
        private var nextID = 1
        var requests: [Int: RequestKind] = [:]
        /// Each one is resumed exactly once, by whoever removes it.
        var calls: [Int: CheckedContinuation<Result<Void, HomeAssistantCommandError>, Never>] = [:]
        var merge = HomeAssistantStateMerge()
        var registry = HomeAssistantRegistry()
        var batch = HomeAssistantStateChange()
        var isRegistryCoolingDown = false
        var wantsRegistry = false

        var isConnected: Bool { stage == .connected && end == nil }

        init(socket: any HomeAssistantSocket, outbox: AsyncStream<String>.Continuation) {
            self.socket = socket
            self.outbox = outbox
        }

        func takeID() -> Int {
            defer { nextID += 1 }
            return nextID
        }
    }

    /// Opens a socket and handles its frames until the attempt has an end.
    func runAttempt(_ session: Session) async -> AttemptEnd {
        let socket = environment.makeSocket(session.server.webSocketURL)
        let (messages, outbox) = AsyncStream<String>.makeStream()
        let attempt = Attempt(socket: socket, outbox: outbox)
        self.attempt = attempt
        let id = attempt.id
        attempt.writer = Task {
            for await message in messages {
                if Task.isCancelled { return }
                do {
                    try await socket.send(message)
                } catch {
                    self.sendFailed(error, attemptID: id)
                    return
                }
            }
        }
        startTimer(.deadline, .seconds(10), for: attempt)

        while attempt.end == nil {
            do {
                let frame = try await socket.receive()
                guard attempt.end == nil else { break }
                await handle(frame: frame, attempt: attempt)
            } catch {
                socketFailed(error, attempt: attempt)
            }
        }
        if self.attempt === attempt { self.attempt = nil }
        return attempt.end ?? .cancelled
    }

    private func sendFailed(_ error: any Error, attemptID: UUID) {
        guard let attempt, attempt.id == attemptID else { return }
        socketFailed(error, attempt: attempt)
    }

    private func socketFailed(_ error: any Error, attempt: Attempt) {
        guard attempt.end == nil, let session else { return }
        let failure = HomeAssistantFailure.classify(error)
        let wasConnected = lastConnected.map { $0 == (session.server.origin, session.generation) } ?? false
        switch failure {
        case .unreachable:
            end(attempt, .retry(.unreachable))
        case .notHomeAssistant where wasConnected:
            // A proxy answers with 502 while Home Assistant restarts.
            end(attempt, .retry(.unreachable))
        default:
            end(attempt, .stop(failure))
        }
    }

    /// Closes the socket, cancels the timers and fails the waiting calls. Only the first end counts.
    func end(_ attempt: Attempt, _ reason: AttemptEnd) {
        guard attempt.end == nil else { return }
        attempt.end = reason
        attempt.timers.values.forEach { $0.cancel() }
        attempt.timers = [:]
        let calls = attempt.calls.values
        attempt.calls = [:]
        calls.forEach { $0.resume(returning: .failure(.unconfirmed)) }
        attempt.outbox.finish()
        attempt.writer?.cancel()
        Task { [socket = attempt.socket] in await socket.close() }
    }

    // MARK: Timers

    /// Replaces a running timer with the same id.
    func startTimer(_ timer: TimerID, _ duration: Duration, for attempt: Attempt) {
        guard attempt.end == nil else { return }
        attempt.timers[timer]?.cancel()
        let id = attempt.id
        attempt.timers[timer] = Task { [clock = environment.clock] in
            guard (try? await clock.sleep(for: duration)) != nil, !Task.isCancelled else { return }
            self.fire(timer, attemptID: id)
        }
    }

    func cancelTimer(_ timer: TimerID, for attempt: Attempt) {
        attempt.timers.removeValue(forKey: timer)?.cancel()
    }

    private func fire(_ timer: TimerID, attemptID: UUID) {
        guard let attempt, attempt.id == attemptID, attempt.end == nil else { return }
        attempt.timers[timer] = nil
        switch timer {
        case .deadline, .pong:
            end(attempt, .retry(.unreachable))
        case .emptyHome:
            becomeConnected(attempt)
        case .batch:
            flush(attempt)
        case .stable:
            session?.retry = 1
        case .ping:
            attempt.outbox.yield(HomeAssistantRequest.ping.json(id: attempt.takeID()))
            startTimer(.pong, .seconds(10), for: attempt)
            startTimer(.ping, .seconds(30), for: attempt)
        case .wake:
            end(attempt, .replace)
        case .registryCooldown:
            attempt.isRegistryCoolingDown = false
            if attempt.wantsRegistry { requestRegistryAfterCooldown(attempt) }
        case let .call(id):
            attempt.calls.removeValue(forKey: id)?.resume(returning: .failure(.unconfirmed))
        }
    }
}
