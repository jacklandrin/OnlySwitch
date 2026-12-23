import ComposableArchitecture

extension ScreenGuideFeature {
    /// Longer than a double click on Send, which can be where Confirm appears.
    static let armDelay: Duration = .milliseconds(700)

    @CasePathable
    public enum PlanAction: Equatable, Sendable {
        case armed
        case confirmTapped
        case declineTapped
        case performed(Int, ScreenGuideActionOutcome)
        case completed
    }

    func armPlan() -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: Self.armDelay)
            await send(.plan(.armed))
        }
        .cancellable(id: CancelID.plan, cancelInFlight: true)
    }

    func reducePlan(_ state: inout State, _ action: PlanAction) -> Effect<Action> {
        guard var plan = state.plan else { return .none }
        switch action {
        case .armed:
            plan.isArmed = true

        case .confirmTapped:
            guard plan.stage == .proposed, plan.isArmed else { return .none }
            guard preferences.allowsSwitchControl() else {
                state.plan = nil
                return .none
            }
            plan.stage = .running
            state.plan = plan
            let actions = plan.items.map(\.action)
            // In order, because some restart Finder or the Dock. One failure does not stop the others: each was
            // confirmed by itself and none depends on another.
            return .run { [switches] send in
                for (index, action) in actions.enumerated() {
                    guard !Task.isCancelled else { return }
                    await send(.plan(.performed(index, await switches.perform(action))))
                }
                await send(.plan(.completed))
            }
            .cancellable(id: CancelID.plan, cancelInFlight: true)

        case .declineTapped:
            guard plan.stage == .proposed else { return .none }
            state.plan = nil
            return .cancel(id: CancelID.plan)

        case let .performed(index, outcome):
            guard plan.stage == .running, plan.items.indices.contains(index) else { return .none }
            plan.items[index].outcome = outcome

        case .completed:
            guard plan.stage == .running else { return .none }
            plan.stage = .finished
        }
        state.plan = plan
        return .none
    }
}
