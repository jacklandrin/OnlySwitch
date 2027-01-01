import Extensions
import Foundation
import OSLog

/// What the messages of the server mean.
extension HomeAssistantConnection {
    func handle(frame: Data, attempt: Attempt) async {
        let messages: [HomeAssistantMessage]
        do {
            messages = try HomeAssistantMessage.parse(frame)
        } catch {
            Logger.homeAssistant.error("Undecodable frame")
            end(attempt, attempt.stage == .greeting ? .stop(.notHomeAssistant) : .retry(.protocolError))
            return
        }
        if attempt.stage == .greeting, messages.first != .authRequired {
            end(attempt, .stop(.notHomeAssistant))
            return
        }
        for message in messages {
            guard attempt.end == nil else { return }
            if message == .authRequired {
                if attempt.stage == .greeting { await authenticate(attempt) }
            } else {
                handle(message, attempt: attempt)
            }
        }
    }

    private func authenticate(_ attempt: Attempt) async {
        guard let session else { return }
        attempt.stage = .authenticating
        // The keychain may ask the user, which must not run into a deadline.
        cancelTimer(.deadline, for: attempt)
        emit(.phase(.authenticating))

        let token: String?
        do {
            token = try await environment.token(session.server.origin)
        } catch {
            Logger.homeAssistant.error("The token could not be read")
            end(attempt, .stop(.credentialUnavailable))
            return
        }
        // The server may have been replaced in the meantime.
        guard attempt.end == nil else { return }
        guard let token, !token.isEmpty else {
            end(attempt, .needsToken)
            return
        }
        startTimer(.deadline, .seconds(10), for: attempt)
        attempt.outbox.yield(HomeAssistantRequest.auth(token: token))
    }

    private func handle(_ message: HomeAssistantMessage, attempt: Attempt) {
        switch message {
        case .authRequired:
            break
        case .authOK:
            if attempt.stage == .authenticating { load(attempt) }
        case .authInvalid:
            end(attempt, .authenticationFailed)
        case .pong:
            cancelTimer(.pong, for: attempt)
        case let .failure(id, code):
            if let call = takeCall(id, of: attempt) {
                call.resume(returning: .failure(.rejected(code: code)))
            } else if attempt.requests[id] == .subscription {
                end(attempt, .stop(.protocolError))
            }
        case let .result(id, payload):
            if let call = takeCall(id, of: attempt) {
                call.resume(returning: .success(()))
            } else {
                handleResult(id, payload, attempt: attempt)
            }
        case let .event(id, event):
            if attempt.requests[id] == .subscription { apply(event, attempt: attempt) }
        }
    }

    private func takeCall(
        _ id: Int,
        of attempt: Attempt
    ) -> CheckedContinuation<Result<Void, HomeAssistantCommandError>, Never>? {
        guard let call = attempt.calls.removeValue(forKey: id) else { return nil }
        cancelTimer(.call(id), for: attempt)
        return call
    }

    // MARK: Loading

    private func load(_ attempt: Attempt) {
        attempt.stage = .loading
        emit(.phase(.loading))
        startTimer(.deadline, .seconds(20), for: attempt)
        attempt.outbox.yield(HomeAssistantRequest.supportedFeatures.json(id: attempt.takeID()))
        requestRegistry(attempt)
        send(.subscribeEntities, as: .subscription, attempt: attempt)
    }

    private func send(_ request: HomeAssistantRequest, as kind: RequestKind, attempt: Attempt) {
        let id = attempt.takeID()
        attempt.requests[id] = kind
        attempt.outbox.yield(request.json(id: id))
    }

    func requestRegistry(_ attempt: Attempt) {
        send(.entityRegistry, as: .entityRegistry, attempt: attempt)
        send(.deviceRegistry, as: .deviceRegistry, attempt: attempt)
        send(.areaRegistry, as: .areaRegistry, attempt: attempt)
    }

    /// For unknown entities, at most once per 10 s.
    func requestRegistryAfterCooldown(_ attempt: Attempt) {
        guard !attempt.isRegistryCoolingDown else {
            attempt.wantsRegistry = true
            return
        }
        attempt.wantsRegistry = false
        attempt.isRegistryCoolingDown = true
        startTimer(.registryCooldown, .seconds(10), for: attempt)
        requestRegistry(attempt)
    }

    /// A list that cannot be read keeps what is known; without any it only loses grouping.
    private func handleResult(_ id: Int, _ payload: Data, attempt: Attempt) {
        let kind = attempt.requests[id]
        // Only the subscription is answered more than once, by its events.
        if kind != .subscription { attempt.requests[id] = nil }
        switch kind {
        case .entityRegistry:
            guard let entries = HomeAssistantRegistry.parseEntries(payload) else { return }
            if attempt.isConnected { markRejoined(entries, attempt: attempt) }
            attempt.registry.entries = entries
        case .deviceRegistry:
            guard let devices = HomeAssistantRegistry.parseDevices(payload) else { return }
            attempt.registry.devices = devices
        case .areaRegistry:
            guard let areas = HomeAssistantRegistry.parseAreas(payload) else { return }
            attempt.registry.areas = areas
        case .subscription:
            // An empty installation sends no event.
            if attempt.stage == .loading { startTimer(.emptyHome, .seconds(2), for: attempt) }
            return
        case nil:
            return
        }
        if attempt.isConnected { emit(.registry(attempt.registry)) }
    }

    // MARK: States

    private func apply(_ event: HomeAssistantStateEvent, attempt: Attempt) {
        let hasUnknownEntity = event.added.keys.contains {
            attempt.merge.states[$0] == nil && attempt.registry.entries[$0] == nil
        }
        let change = attempt.merge.apply(event)
        if event.skippedCount > 0 {
            Logger.homeAssistant.warning("Skipped \(event.skippedCount, privacy: .public) undecodable entities")
        }
        guard attempt.stage == .connected else {
            if attempt.stage == .loading { becomeConnected(attempt) }
            return
        }
        if hasUnknownEntity { requestRegistryAfterCooldown(attempt) }
        addToBatch(change, attempt: attempt)
    }

    func becomeConnected(_ attempt: Attempt) {
        guard attempt.end == nil, let session else { return }
        cancelTimer(.deadline, for: attempt)
        cancelTimer(.emptyHome, for: attempt)
        attempt.stage = .connected
        lastConnected = (session.server.origin, session.generation)

        let registry = attempt.registry
        let entities = attempt.merge.states.map { registry.entity($0.key, state: $0.value) }
        Logger.homeAssistant.info("Loaded \(entities.count, privacy: .public) entities")
        emit(.registry(registry))
        emit(.replaced(entities))
        emit(.phase(.connected))
        startTimer(.stable, .seconds(60), for: attempt)
        startTimer(.ping, .seconds(30), for: attempt)
    }

    /// Reports the entities again that a new entity list renames or moves.
    private func markRejoined(
        _ entries: [HomeAssistantEntityID: HomeAssistantRegistryEntry],
        attempt: Attempt
    ) {
        let ids = attempt.merge.states.keys.filter { entries[$0] != attempt.registry.entries[$0] }
        addToBatch(HomeAssistantStateChange(updated: Set(ids)), attempt: attempt)
    }

    // MARK: Batching

    private func addToBatch(_ change: HomeAssistantStateChange, attempt: Attempt) {
        guard change != HomeAssistantStateChange() else { return }
        if attempt.batch == HomeAssistantStateChange() {
            startTimer(.batch, .milliseconds(250), for: attempt)
        }
        attempt.batch.updated.subtract(change.removed)
        attempt.batch.updated.formUnion(change.updated)
        attempt.batch.removed.subtract(change.updated)
        attempt.batch.removed.formUnion(change.removed)
    }

    func flush(_ attempt: Attempt) {
        let batch = attempt.batch
        attempt.batch = HomeAssistantStateChange()
        let entities = batch.updated.compactMap { id in
            attempt.merge.states[id].map { attempt.registry.entity(id, state: $0) }
        }
        emit(.changed(entities, removed: Array(batch.removed)))
    }
}
