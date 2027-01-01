import ComposableArchitecture
import Extensions
import Foundation
import HomeAssistant
import OSLog
import RemoteCore

/// Bridges the one Home Assistant session of the Mac to remote peers. A subscribed peer is one host of the store.
///
/// A peer gets the entities ticked in the settings and those it asks for by id, and may operate exactly these.
@MainActor
final class RemoteHomeAssistantProvider {
    static let shared = RemoteHomeAssistantProvider(store: SettingsVM.shared.homeAssistantStore)

    private let store: StoreOf<HomeAssistantFeature>
    private let interval: Duration
    private let clock: any Clock<Duration>
    private var peers: [UUID: Peer] = [:]

    /// - Parameter interval: The shortest time between two snapshots for one peer.
    init(
        store: StoreOf<HomeAssistantFeature>,
        interval: Duration = .milliseconds(500),
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.store = store
        self.interval = interval
        self.clock = clock
    }

    /// The next snapshot is complete and comes at once, also if nothing changed.
    func subscribe(peerID: UUID, _ subscription: RemoteHomeAssistantSubscription) {
        guard !subscription.scope.isEmpty else { return unsubscribe(peerID: peerID) }
        if let peer = peers[peerID] {
            peers[peerID] = Peer(hostID: peer.hostID, subscription: subscription)
        } else {
            let hostID = UUID()
            peers[peerID] = Peer(hostID: hostID, subscription: subscription)
            store.send(.appeared(hostID: hostID))
        }
    }

    func unsubscribe(peerID: UUID) {
        guard let peer = peers.removeValue(forKey: peerID) else { return }
        store.send(.disappeared(hostID: peer.hostID))
    }

    /// The first one after `subscribe` at once. After that the newest state, at most once per `interval` and only if
    /// the peer would see a difference. Nothing is collected while nobody asks.
    func nextSnapshot(peerID: UUID) async -> RemoteHomeAssistantSnapshot? {
        var waits = peers[peerID]?.sent != nil
        while true {
            if waits { try? await clock.sleep(for: interval) }
            waits = true
            guard !Task.isCancelled, let peer = peers[peerID] else { return nil }
            let source = Source(store.state)
            // Mapping sorts all entities of the scope, which is not worth it for an unchanged session.
            guard source != peer.source else { continue }
            let (snapshot, omitted) = RemoteHomeAssistantMapper.map(store.state, for: peer.subscription)
            peers[peerID]?.source = source
            if omitted > 0, omitted != peer.omitted {
                Logger.homeAssistant.warning("A remote snapshot left out \(omitted, privacy: .public) entities")
            }
            peers[peerID]?.omitted = omitted
            guard snapshot != peer.sent else { continue }
            peers[peerID]?.sent = snapshot
            return snapshot
        }
    }

    /// The task ends when the entity has no running and no waiting call, with the outcome of the newest one. A value
    /// of a running drag is answered at once.
    func submit(
        _ command: RemoteHomeAssistantCommand, peerID: UUID
    ) -> Task<RemoteHomeAssistantCommandResult, Never> {
        let requestID = command.requestID
        func answer(
            _ failure: RemoteHomeAssistantCommandResult.Failure?
        ) -> Task<RemoteHomeAssistantCommandResult, Never> {
            Task { .init(requestID: requestID, failure: failure) }
        }
        // Permission, connection, entity, action: a refusal never says more than the peer may know.
        guard let id = HomeAssistantEntityID(command.entityID),
              store.selected.contains(id)
                || peers[peerID]?.subscription.scope.entityIDs.contains(id.rawValue) == true
        else { return answer(.notFound) }
        guard store.phase == .connected else { return answer(.notConnected) }
        guard let entity = store.home.entities[id] else { return answer(.notFound) }
        let action: HomeAssistantAction
        switch command.action {
        case .turnOn: action = .turnOn
        case .turnOff: action = .turnOff
        case .run: action = .run
        case .press: action = .press
        case let .setBrightness(percent, _): action = .setBrightness(percent: percent)
        case .unsupported: return answer(.notSupported)
        }
        do {
            _ = try HomeAssistantServiceCall.make(action, for: entity)
        } catch {
            return answer(.init(error))
        }
        // The session decides what is sent, as for the controls of the Mac.
        guard case let .setBrightness(percent, isFinal) = command.action else {
            store.send(.actionTapped(id, action))
            return result(of: id, requestID: requestID)
        }
        // Reporting the released value again could send it a second time.
        if !isFinal || store.drafts[id] != HomeAssistantDraft(percent: percent, isDragging: true) {
            store.send(.brightnessChanged(id, Double(percent)))
        }
        guard isFinal else { return answer(nil) }
        store.send(.brightnessCommitted(id))
        return result(of: id, requestID: requestID)
    }

    /// Observes from now on, so that nothing is missed between the action and the first look at the session.
    private func result(
        of id: HomeAssistantEntityID, requestID: UUID
    ) -> Task<RemoteHomeAssistantCommandResult, Never> {
        let (outcomes, continuation) = AsyncStream.makeStream(
            of: RemoteHomeAssistantCommandOutcome.self, bufferingPolicy: .bufferingOldest(1)
        )
        var watch = RemoteHomeAssistantCommandWatch(id: id, generation: store.generation)
        let subscription = UncheckedSendable(store.publisher.sink(
            receiveCompletion: { _ in continuation.finish() },
            receiveValue: { state in
                guard let outcome = watch.outcome(in: state) else { return }
                continuation.yield(outcome)
                continuation.finish()
            }
        ))
        return Task {
            defer { subscription.value.cancel() }
            for await outcome in outcomes { return .init(requestID: requestID, failure: outcome.failure) }
            return .init(requestID: requestID, failure: .unconfirmed)
        }
    }
}

private extension RemoteHomeAssistantProvider {
    struct Peer {
        /// Stays for the whole subscription, also when the scope changes.
        let hostID: UUID
        var subscription: RemoteHomeAssistantSubscription
        /// What the last snapshot was made of, and the snapshot. `nil` for a new scope.
        var source: Source?
        var sent: RemoteHomeAssistantSnapshot?
        var omitted = 0
    }

    /// Everything of the session a snapshot depends on. Comparing unchanged dictionaries costs nothing.
    struct Source: Equatable {
        let phase: HomeAssistantPhase
        let home: HomeAssistantHome
        let selected: Set<HomeAssistantEntityID>
        let drafts: [HomeAssistantEntityID: HomeAssistantDraft]

        init(_ state: HomeAssistantFeature.State) {
            phase = state.phase
            home = state.home
            selected = state.selected
            drafts = state.drafts
        }
    }
}
