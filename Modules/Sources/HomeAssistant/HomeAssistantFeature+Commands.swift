import ComposableArchitecture
import Foundation

extension HomeAssistantFeature.State {
    /// Whether a control is enabled: connected, known, not read-only and not unavailable.
    /// A scene, script or button that is `unknown` can be operated.
    public func canOperate(_ id: HomeAssistantEntityID) -> Bool {
        guard phase == .connected, let entity = home.entities[id], entity.control != .readOnly else { return false }
        switch entity.state {
        case .unavailable: return false
        case .unknown: return entity.control == .run || entity.control == .press
        default: return true
        }
    }

    /// Whether a newer wish waits for the running call of the entity.
    public func hasWaitingCommand(_ id: HomeAssistantEntityID) -> Bool { queued[id] != nil }

    /// What a slider shows: the draft, otherwise the value of Home Assistant, 0 for a light that is off.
    public func brightnessPercent(of id: HomeAssistantEntityID) -> Int {
        drafts[id]?.percent ?? reportedPercent(of: id)
    }

    private func reportedPercent(of id: HomeAssistantEntityID) -> Int {
        guard let entity = home.entities[id], entity.state == .on, let raw = entity.attributes.brightness else {
            return 0
        }
        return HomeAssistantBrightness.percent(fromRaw: raw)
    }

    mutating func removeDraft(_ id: HomeAssistantEntityID) {
        drafts[id] = nil
        sent[id] = nil
    }

    /// Ends a released draft once Home Assistant reports a value within 2 points of it.
    mutating func settleDraft(_ id: HomeAssistantEntityID) {
        guard hasReachedReleasedDraft(id) else { return }
        removeDraft(id)
    }

    /// Whether Home Assistant reports the value of a released draft. 1 % is not off, so 0 only matches 0.
    func hasReachedReleasedDraft(_ id: HomeAssistantEntityID) -> Bool {
        guard let draft = drafts[id], !draft.isDragging else { return false }
        let reported = reportedPercent(of: id)
        return draft.percent == 0 ? reported == 0 : reported > 0 && abs(reported - draft.percent) <= 2
    }

    /// For an entity that is gone.
    mutating func forget(_ id: HomeAssistantEntityID) {
        removeDraft(id)
        queued[id] = nil
        errors[id] = nil
    }

    /// For a connection that ends or is replaced.
    mutating func forgetCommands() {
        drafts = [:]
        sent = [:]
        throttled = []
        queued = [:]
        inFlight = []
        errors = [:]
    }
}

extension HomeAssistantFeature {
    /// Sends one call, or keeps it as the newest wish while a call for the entity runs.
    func submit(
        _ action: HomeAssistantAction, for id: HomeAssistantEntityID, _ state: inout State
    ) -> EffectOf<Self> {
        guard state.canOperate(id), let entity = state.home.entities[id],
              let call = try? HomeAssistantServiceCall.make(action, for: entity)
        else { return .none }
        guard !state.inFlight.contains(id) else {
            state.queued[id] = action
            return .none
        }
        state.inFlight.insert(id)
        state.errors[id] = nil
        let generation = state.generation
        return .run { [client] send in
            var failure: HomeAssistantCommandError?
            do {
                try await client.perform(call, generation)
            } catch let error as HomeAssistantCommandError {
                failure = error
            } catch {
                failure = .unconfirmed
            }
            await send(.commandFinished(id, generation: generation, error: failure))
        }
    }

    func commandFinished(
        _ id: HomeAssistantEntityID, generation: UInt64, error: HomeAssistantCommandError?, _ state: inout State
    ) -> EffectOf<Self> {
        guard generation == state.generation, state.inFlight.remove(id) != nil else { return .none }
        let next = state.queued.removeValue(forKey: id)
        var effects: [EffectOf<Self>] = []
        if let error {
            state.errors[id] = error
            // A newer value that waits is not the one that failed.
            if next == nil {
                if state.drafts[id]?.isDragging == false {
                    state.removeDraft(id)
                    effects.append(.cancel(id: CancelID.draft(id)))
                } else {
                    state.sent[id]?.failed = true
                }
            }
        }
        if let next {
            effects.append(submit(next, for: id, &state))
        } else if state.hasReachedReleasedDraft(id) {
            effects.append(expireDraft(id, after: Self.reachedDraft))
        }
        return .merge(effects)
    }

    // MARK: - Brightness

    func brightnessChanged(_ id: HomeAssistantEntityID, _ value: Double, _ state: inout State) -> EffectOf<Self> {
        guard value.isFinite, state.canOperate(id), state.home.entities[id]?.control == .light(dimmable: true) else {
            return .none
        }
        let percent = Int(min(max(value, 0), 100).rounded())
        state.drafts[id] = HomeAssistantDraft(percent: percent, isDragging: true)
        // Also replaces the expiry of a draft that was released before.
        let idle = EffectOf<Self>.run { [clock] send in
            try await clock.sleep(for: Self.idleDrag)
            await send(.brightnessCommitted(id))
        }
        .cancellable(id: CancelID.draft(id), cancelInFlight: true)
        guard !state.throttled.contains(id) else { return idle }
        return .merge(idle, sendDragged(percent, for: id, &state))
    }

    /// Sends a value during a drag and holds back the next one for 150 ms.
    private func sendDragged(_ percent: Int, for id: HomeAssistantEntityID, _ state: inout State) -> EffectOf<Self> {
        state.sent[id] = SentBrightness(percent: percent)
        state.throttled.insert(id)
        let throttle = EffectOf<Self>.run { [clock] send in
            try await clock.sleep(for: .milliseconds(150))
            await send(.throttleEnded(id))
        }
        .cancellable(id: CancelID.throttle(id), cancelInFlight: true)
        return .merge(submit(.setBrightness(percent: percent), for: id, &state), throttle)
    }

    func throttleEnded(_ id: HomeAssistantEntityID, _ state: inout State) -> EffectOf<Self> {
        state.throttled.remove(id)
        guard let draft = state.drafts[id], draft.isDragging, state.sent[id]?.percent != draft.percent else {
            return .none
        }
        return sendDragged(draft.percent, for: id, &state)
    }

    func brightnessCommitted(_ id: HomeAssistantEntityID, _ state: inout State) -> EffectOf<Self> {
        guard let draft = state.drafts[id], draft.isDragging else { return .none }
        let isSent = state.sent[id].map { $0.percent == draft.percent && !$0.failed } ?? false
        state.drafts[id]?.isDragging = false
        state.sent[id] = nil
        state.throttled.remove(id)
        // A value that was reported during the drag may never be reported again.
        let isReached = isSent && !state.inFlight.contains(id) && state.hasReachedReleasedDraft(id)
        return .merge(
            .cancel(id: CancelID.throttle(id)),
            isSent ? .none : submit(.setBrightness(percent: draft.percent), for: id, &state),
            expireDraft(id, after: isReached ? Self.reachedDraft : Self.releasedDraft)
        )
    }

    private func expireDraft(_ id: HomeAssistantEntityID, after duration: Duration) -> EffectOf<Self> {
        .run { [clock] send in
            try await clock.sleep(for: duration)
            await send(.draftExpired(id))
        }
        .cancellable(id: CancelID.draft(id), cancelInFlight: true)
    }
}
