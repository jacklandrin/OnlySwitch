import ComposableArchitecture
import Foundation
import RemoteCore

/// The way to the Mac: one message at a time, results, and the values of the sliders.
extension RemoteHomeAssistantFeature {
    func enqueue(_ message: Message, state: inout State) -> Effect<Action> {
        if case .subscription = message {
            // One that was replaced before it left is not worth sending.
            state.outbox.removeAll { if case .subscription = $0 { true } else { false } }
        }
        state.outbox.append(message)
        return sendNext(&state)
    }

    private func sendNext(_ state: inout State) -> Effect<Action> {
        guard state.sending == nil, state.outbox.isEmpty == false else { return .none }
        let message = state.outbox.removeFirst()
        state.sending = message
        return .run { [connection] send in
            do {
                switch message {
                case let .subscription(subscription): try await connection.setHomeAssistantSubscription(subscription)
                case let .command(command): try await connection.sendHomeAssistant(command)
                }
                await send(.sendFinished(nil))
            } catch is CancellationError {
            } catch {
                await send(.sendFinished(
                    error as? RemoteProtocolError ?? .init(code: .executionFailed, message: error.localizedDescription)
                ))
            }
        }
        // One that was forgotten together with its connection must not finish in the name of this one.
        .cancellable(id: CancelID.send, cancelInFlight: true)
        .cancellable(id: CancelID.all)
    }

    func finishSending(_ error: RemoteProtocolError?, state: inout State) -> Effect<Action> {
        let message = state.sending
        state.sending = nil
        var result = Effect<Action>.none
        if let error {
            if error.code == .upgradeRequired { state.isUpgradeRequired = true }
            if case let .command(command) = message {
                result = finish(command.requestID, failure: .unconfirmed, state: &state)
            }
        }
        return .merge(result, sendNext(&state))
    }

    func submit(
        _ action: RemoteHomeAssistantCommand.Action, for entityID: String, state: inout State
    ) -> Effect<Action> {
        state.failures[entityID] = nil
        guard state.pending.count < RemoteHomeAssistantLimits.pendingCommands else {
            state.failures[entityID] = .rejected
            state.drafts[entityID] = nil
            return .none
        }
        let requestID = uuid()
        state.pending[requestID] = entityID
        return .merge(
            enqueue(.command(.init(requestID: requestID, entityID: entityID, action: action)), state: &state),
            after(Self.commandTimeout, send: .commandTimedOut(requestID), id: .timeout(requestID))
        )
    }

    /// The result of a command. Only the newest one of an entity says how it ended.
    func finish(
        _ requestID: UUID, failure: RemoteHomeAssistantCommandResult.Failure?, state: inout State
    ) -> Effect<Action> {
        guard let entityID = state.pending.removeValue(forKey: requestID) else { return .none }
        state.outbox.removeAll { if case let .command(command) = $0 { command.requestID == requestID } else { false } }
        if let failure, state.pending.values.contains(entityID) == false {
            state.failures[entityID] = failure
            if state.drafts[entityID]?.isDragging == false { state.drafts[entityID] = nil }
        }
        // A value that was reported during the drag may never be reported again.
        let isSettled = failure == nil && state.pending.values.contains(entityID) == false
            && hasReachedReleasedDraft(entityID, state: state)
        return .merge(
            .cancel(id: CancelID.timeout(requestID)),
            isSettled
                ? after(Self.reachedDraftTimeout, send: .draftExpired(entityID), id: .draft(entityID)) : .none
        )
    }

    /// Without Plus nothing that has not left yet may leave.
    func holdBackCommands(state: inout State) -> Effect<Action> {
        var effects = [discardDrafts(state: &state)]
        for case let .command(command) in state.outbox {
            state.pending[command.requestID] = nil
            effects.append(.cancel(id: CancelID.timeout(command.requestID)))
        }
        state.outbox.removeAll { if case .command = $0 { true } else { false } }
        return .merge(effects)
    }

    // MARK: Slider

    func drag(_ entityID: String, to percent: Double, state: inout State) -> Effect<Action> {
        guard percent.isFinite, state.canOperate(entityID),
              state.entity(entityID)?.control == .dimmableLight else { return .none }
        guard state.isEntitled else { return .send(.delegate(.plusRequired)) }
        let value = Int(min(max(percent, 0), 100).rounded())
        state.drafts[entityID] = .init(percent: value, isDragging: true)
        state.failures[entityID] = nil
        return .merge(
            .cancel(id: CancelID.draft(entityID)),
            after(Self.idleDrag, send: .brightnessCommitted(entityID: entityID), id: .idleDrag(entityID)),
            state.throttled[entityID] == nil ? sendDragValue(value, for: entityID, state: &state) : .none
        )
    }

    /// A value of a running drag. Its result is not awaited.
    func sendDragValue(_ percent: Int, for entityID: String, state: inout State) -> Effect<Action> {
        removeWaitingDragValues(of: entityID, state: &state)
        state.throttled[entityID] = percent
        let command = RemoteHomeAssistantCommand(
            requestID: uuid(), entityID: entityID, action: .setBrightness(percent: percent, isFinal: false)
        )
        return .merge(
            enqueue(.command(command), state: &state),
            after(Self.throttle, send: .throttleEnded(entityID), id: .throttle(entityID))
        )
    }

    func endDrag(_ entityID: String, state: inout State) -> Effect<Action> {
        guard let draft = state.drafts[entityID], draft.isDragging else { return .none }
        guard state.isEntitled, state.canOperate(entityID) else { return discardDraft(of: entityID, state: &state) }
        state.drafts[entityID]?.isDragging = false
        state.throttled[entityID] = nil
        removeWaitingDragValues(of: entityID, state: &state)
        return .merge(
            .cancel(id: CancelID.throttle(entityID)),
            .cancel(id: CancelID.idleDrag(entityID)),
            after(Self.draftTimeout, send: .draftExpired(entityID), id: .draft(entityID)),
            submit(.setBrightness(percent: draft.percent, isFinal: true), for: entityID, state: &state)
        )
    }

    /// A released value gives way once the Mac reports it. A light that is gone has no slider.
    func reconcileDrafts(state: inout State) -> Effect<Action> {
        let effects = state.drafts.keys.map { entityID -> Effect<Action> in
            guard let entity = state.entity(entityID), entity.control == .dimmableLight,
                  entity.brightness != nil else { return discardDraft(of: entityID, state: &state) }
            guard hasReachedReleasedDraft(entityID, state: state) else { return .none }
            return discardDraft(of: entityID, state: &state)
        }
        return .merge(effects)
    }

    private func hasReachedReleasedDraft(_ entityID: String, state: State) -> Bool {
        guard let draft = state.drafts[entityID], draft.isDragging == false,
              let reported = state.entity(entityID)?.brightness else { return false }
        // 1 % is not off, so 0 only matches 0.
        return draft.percent == 0 ? reported == 0 : reported > 0 && abs(reported - draft.percent) <= 2
    }

    func discardDrafts(state: inout State) -> Effect<Action> {
        .merge(state.drafts.keys.map { discardDraft(of: $0, state: &state) })
    }

    private func discardDraft(of entityID: String, state: inout State) -> Effect<Action> {
        state.drafts[entityID] = nil
        state.throttled[entityID] = nil
        removeWaitingDragValues(of: entityID, state: &state)
        return .merge(
            .cancel(id: CancelID.throttle(entityID)),
            .cancel(id: CancelID.idleDrag(entityID)),
            .cancel(id: CancelID.draft(entityID))
        )
    }

    private func removeWaitingDragValues(of entityID: String, state: inout State) {
        state.outbox.removeAll {
            guard case let .command(command) = $0, command.entityID == entityID,
                  case .setBrightness(_, isFinal: false) = command.action else { return false }
            return true
        }
    }

    private func after(_ duration: Duration, send action: Action, id: CancelID) -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: duration)
            await send(action)
        }
        .cancellable(id: id, cancelInFlight: true)
        .cancellable(id: CancelID.all)
    }
}
