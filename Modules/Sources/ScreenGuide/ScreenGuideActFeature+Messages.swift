import ComposableArchitecture
import Extensions
import Foundation
import os

/// What the user says or types while a run goes on.
extension ScreenGuideActFeature {
    static let messageLength = 1000
    /// The first and the latest ones are sent.
    static let maximumMessages = 20
    static let holdingLimit: Duration = .seconds(60)

    func heard(_ state: inout State, _ message: String) -> Effect<Action> {
        guard state.isRunning, state.pendingEnd == nil, state.run != nil else { return .none }
        let message = String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.messageLength))
        guard !message.isEmpty else { return .none }
        if ScreenGuideInstantCommand.isStop(message) { return stop(&state, .stopped) }
        if state.isWaiting { ScreenGuideActLog.answered(.message) }
        state.messages.append(message)
        // The limits are for what the user has asked for now.
        state.stopWaiting()
        state.worked = .zero
        state.budgetStart = state.records.count
        state.looksAtMessage = state.generation
        state.last?.unchanged = 0
        state.circles = ScreenGuideActCircles()
        state.summary?.end = .message
        guard case .performing = state.stage else { return look(&state) }
        // The step under way ends by itself. Nothing else of the reply to the older messages is used.
        state.dropReply()
        state.replyEnd = .complete(wantsPicture: false)
        state.isSuperseded = true
        return .cancel(id: CancelID.request)
    }

    /// While the user speaks or types, no new step starts. A step already under way and looking go on.
    func hold(_ state: inout State, _ isHolding: Bool) -> Effect<Action> {
        guard state.isRunning, state.pendingEnd == nil else { return .none }
        if isHolding {
            let timer = Effect<Action>.run { [clock] send in
                try await clock.sleep(for: Self.holdingLimit)
                await send(.holding(false))
            }
            .cancellable(id: CancelID.hold, cancelInFlight: true)
            guard !state.isHolding else { return timer }
            state.isHolding = true
            state.stopWaiting()
            switch state.stage {
            case .confirming, .previewing, .handingOver:
                state.isArmed = false
                return .merge(timer, .cancel(id: CancelID.step))
            default: return timer
            }
        }
        guard state.isHolding else { return .none }
        state.isHolding = false
        return .merge(.cancel(id: CancelID.hold), resume(&state))
    }

    /// Stands for the button of the step. Only the step with this identity counts. The
    /// engine compares everything again before it acts, as after a click.
    func agreed(_ state: inout State, _ id: ScreenGuideStep.ID) -> Effect<Action> {
        guard state.pendingEnd == nil, state.isWaiting, let step = state.step, state.isCurrent(id, step) else { return hold(&state, false) }
        state.isHolding = false
        ScreenGuideActLog.answered(.voice)
        let effect: Effect<Action>
        if case .handingOver = state.stage {
            state.record(step, .leftToUser)
            effect = look(&state)
        } else {
            effect = preferences.allowsAct() ? perform(&state, state.confirmedStep ?? step) : finish(&state, .notAllowed)
        }
        return .merge(.cancel(id: CancelID.hold), effect)
    }

    private func resume(_ state: inout State) -> Effect<Action> {
        switch state.stage {
        case let .previewing(step):
            guard let look = state.last else { return .none }
            return preview(&state, step, look.observation)
        case let .confirming(step, warnings):
            guard let look = state.last else { return .none }
            return confirm(&state, step, warnings, look.observation)
        case let .handingOver(step, _):
            return wait(step.id, limit: Self.handOverLimit)
        case .looking:
            // Only the first look has no reply yet to go on with.
            return next(&state)
        case .offered, .performing, .finished:
            return .none
        }
    }

    /// Logs once how the current reply went: fixed words and numbers only.
    func report(_ state: inout State) {
        guard var summary = state.summary else { return }
        state.summary = nil
        if summary.end == .complete {
            switch state.replyEnd {
            case .complete(wantsPicture: true): summary.end = .wantsPicture
            case .badLine: summary.end = .badLine
            case .failed: summary.end = .failed
            default: break
            }
        }
        Logger.screenGuide.notice("Act reply: \(summary.text, privacy: .public)")
    }
}
