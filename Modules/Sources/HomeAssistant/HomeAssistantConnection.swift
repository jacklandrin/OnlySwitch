import Dependencies
import Extensions
import Foundation
import OSLog

/// Owns the socket, the retries and the ping of one server at a time.
///
/// Two levels of state: a `Session` lives as long as the stream of one `connect` call, an `Attempt`
/// as long as one socket. An attempt that has an end ignores everything that still arrives for it,
/// so every `await` is followed by a check of `end`.
actor HomeAssistantConnection {
    struct Environment: Sendable {
        /// Returns at once. Connection errors come from `send` and `receive`.
        var makeSocket: @Sendable (URL) -> any HomeAssistantSocket
        /// The token for an origin, asked for after `auth_required` and right before `auth` is sent.
        var token: @Sendable (_ origin: String) async throws -> String?
        var systemEvents: HomeAssistantSystemEventsClient
        var clock: any Clock<Duration>
        /// -1 to 1, see `HomeAssistantBackoff`.
        var jitter: @Sendable () -> Double
    }

    /// The state of one `connect` call. Confined to the actor.
    final class Session {
        let ticket: Int
        let generation: UInt64
        let server: HomeAssistantServer
        let updates: AsyncStream<HomeAssistantUpdate>.Continuation
        var tasks: [Task<Void, Never>] = []
        /// The number of the next retry, which selects its delay.
        var retry = 1
        /// Set while the run loop waits between two attempts.
        var wake: AsyncStream<Void>.Continuation?
        var wakeTimer: Task<Void, Never>?
        /// A wait with a delay that a system event may still shorten.
        var canShortenWait = false

        init(
            ticket: Int,
            generation: UInt64,
            server: HomeAssistantServer,
            updates: AsyncStream<HomeAssistantUpdate>.Continuation
        ) {
            self.ticket = ticket
            self.generation = generation
            self.server = server
            self.updates = updates
        }
    }

    let environment: Environment
    var session: Session?
    var attempt: Attempt?
    /// The last server that reached `connected`. Its bad HTTP responses are taken for a restart.
    var lastConnected: (origin: String, generation: UInt64)?
    /// Orders `connect` calls, whose tasks may start in any order.
    private nonisolated let tickets = LockIsolated(0)
    private var newestTicket = 0
    private var cancelledTickets: Set<Int> = []

    init(environment: Environment) {
        self.environment = environment
    }

    /// Replaces the connection before it and closes its socket. The stream stays open in every phase
    /// and ends only when it is cancelled, which closes the socket, or replaced.
    ///
    /// A frame is handled completely before the next `receive()`.
    nonisolated func connect(to server: HomeAssistantServer, generation: UInt64) -> AsyncStream<HomeAssistantUpdate> {
        let ticket = tickets.withValue { value in
            value += 1
            return value
        }
        let (stream, continuation) = AsyncStream<HomeAssistantUpdate>.makeStream()
        continuation.onTermination = { _ in
            Task { await self.stop(ticket) }
        }
        Task {
            await self.start(Session(ticket: ticket, generation: generation, server: server, updates: continuation))
        }
        return stream
    }

    /// Returns after Home Assistant confirmed the call. Throws `.notConnected`, `.unconfirmed` or `.rejected`.
    func perform(_ call: HomeAssistantServiceCall, generation: UInt64) async throws(HomeAssistantCommandError) {
        guard let session, session.generation == generation, let attempt, attempt.isConnected else {
            throw .notConnected
        }
        let result: Result<Void, HomeAssistantCommandError> = await withCheckedContinuation { continuation in
            let id = attempt.takeID()
            attempt.calls[id] = continuation
            startTimer(.call(id), .seconds(10), for: attempt)
            attempt.outbox.yield(HomeAssistantRequest.call(call).json(id: id))
        }
        try result.get()
    }

    /// Reads the three registries again.
    func refresh() {
        guard let attempt, attempt.isConnected else { return }
        requestRegistry(attempt)
    }

    /// Connects at once from `waiting`, `needsToken`, `authenticationFailed` and `failed`.
    func retryNow() {
        guard let session else { return }
        endWait(session)
    }

    // MARK: Session

    private func start(_ new: sending Session) {
        guard new.ticket > newestTicket, cancelledTickets.remove(new.ticket) == nil else {
            new.updates.finish()
            return
        }
        newestTicket = new.ticket
        endSession()
        session = new

        let ticket = new.ticket
        let events = environment.systemEvents.events()
        new.tasks = [
            Task {
                for await event in events { self.handle(event, ticket: ticket) }
            },
            Task { await self.run(ticket: ticket) },
        ]
    }

    private func stop(_ ticket: Int) {
        if session?.ticket == ticket {
            endSession()
        } else if ticket > newestTicket {
            cancelledTickets.insert(ticket)
        }
    }

    private func endSession() {
        guard let old = session else { return }
        session = nil
        if let attempt {
            end(attempt, .cancelled)
            self.attempt = nil
        }
        old.wakeTimer?.cancel()
        old.wake?.finish()
        old.tasks.forEach { $0.cancel() }
        old.updates.finish()
    }

    func emit(_ event: HomeAssistantUpdate.Event) {
        guard let session else { return }
        if case let .phase(phase) = event {
            // Phases carry no data of the server.
            Logger.homeAssistant.info("Phase: \(String(describing: phase), privacy: .public)")
        }
        session.updates.yield(HomeAssistantUpdate(generation: session.generation, event: event))
    }

    // MARK: Retrying

    private func run(ticket: Int) async {
        while let session, session.ticket == ticket {
            emit(.phase(.connecting))
            let outcome = await runAttempt(session)
            guard self.session?.ticket == ticket else { return }

            switch outcome {
            case .cancelled:
                return
            case .replace:
                continue
            case .needsToken:
                await wait(session, delay: nil, phase: .needsToken)
            case .authenticationFailed:
                await wait(session, delay: nil, phase: .authenticationFailed)
            case let .stop(failure):
                await wait(session, delay: nil, phase: .failed(failure))
            case let .retry(failure):
                let number = session.retry
                session.retry += 1
                let delay = HomeAssistantBackoff.delay(attempt: number, jitter: environment.jitter())
                await wait(session, delay: delay, phase: .waiting(attempt: number, failure))
            }
        }
    }

    /// Reports `phase` and returns when the delay is over or `endWait` is called. Without a delay only
    /// the latter ends it. Cancelling the task ends the iteration too, so nothing is left hanging.
    private func wait(_ session: Session, delay: Duration?, phase: HomeAssistantPhase) async {
        let (signal, wake) = AsyncStream<Void>.makeStream()
        session.wake = wake
        session.canShortenWait = delay != nil
        if let delay { startWakeTimer(session, delay) }
        emit(.phase(phase))
        for await _ in signal { break }
    }

    private func startWakeTimer(_ session: Session, _ delay: Duration) {
        session.wakeTimer?.cancel()
        let ticket = session.ticket
        session.wakeTimer = Task { [clock = environment.clock] in
            guard (try? await clock.sleep(for: delay)) != nil, !Task.isCancelled else { return }
            if let session = self.session, session.ticket == ticket { self.endWait(session) }
        }
    }

    private func endWait(_ session: Session) {
        session.wakeTimer?.cancel()
        session.wakeTimer = nil
        session.wake?.yield()
        session.wake?.finish()
        session.wake = nil
    }

    private func handle(_ event: HomeAssistantSystemEventsClient.Event, ticket: Int) {
        guard let session, session.ticket == ticket else { return }
        if session.wake != nil {
            // Wake and network often arrive together; only the first one starts the 2 s.
            guard session.canShortenWait else { return }
            session.canShortenWait = false
            startWakeTimer(session, .seconds(2))
        } else if event == .didWake, let attempt, attempt.end == nil {
            // A socket that looks connected is often dead after sleep.
            startTimer(.wake, .seconds(2), for: attempt)
        }
    }
}
