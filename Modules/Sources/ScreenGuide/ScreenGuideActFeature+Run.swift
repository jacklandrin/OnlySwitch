import ComposableArchitecture
import Extensions
import Foundation
import os

extension ScreenGuideActFeature {
    func arm() -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: ScreenGuideFeature.armDelay)
            await send(.armed(nil))
        }
        .cancellable(id: CancelID.step, cancelInFlight: true)
    }

    /// Reads the window again. What was left of the last reply is dropped, and its request ends.
    func look(_ state: inout State) -> Effect<Action> {
        guard let run = state.run else { return finish(&state, .stopped) }
        state.stopWaiting()
        state.dropReply()
        if state.attempts >= Self.maximumSteps || state.generation >= Self.maximumLooks { return finish(&state, .stepLimit) }
        guard state.remaining > .zero else { return finish(&state, .timeLimit) }
        state.generation += 1
        state.stage = .looking
        state.isArmed = false
        state.reason = ""
        state.waitingSince = Stopwatch(elapsed: screenGuideStopwatch(clock))
        let request = ScreenGuideActLooker.Request(
            run: run, generation: state.generation, context: state.context, goal: state.goal,
            records: state.records, last: state.last, wantsPicture: state.wantsPicture, remaining: state.remaining
        )
        state.wantsPicture = false
        let looker = ScreenGuideActLooker(act: act, model: model, preferences: preferences, clock: clock)
        return .merge(
            .cancel(id: CancelID.step),
            .run { send in await looker.look(request, send: send) }
                .cancellable(id: CancelID.request, cancelInFlight: true)
        )
    }

    /// Nothing is in hand: the next step of the reply, or what its end says.
    func next(_ state: inout State) -> Effect<Action> {
        if !state.waiting.isEmpty { return take(&state, state.waiting.removeFirst()) }
        switch state.replyEnd {
        case nil:
            // Another step could not be taken, so there is nothing to wait for.
            if state.attempts >= Self.maximumSteps { return finish(&state, .stepLimit) }
            state.stage = .looking
            state.isArmed = false
            state.reason = ""
            if state.waitingSince == nil { state.waitingSince = Stopwatch(elapsed: screenGuideStopwatch(clock)) }
            return .cancel(id: CancelID.step)
        case .complete:
            return look(&state)
        case .badLine:
            // One bad reply is forgiven by looking again.
            state.badReplies += 1
            return state.badReplies >= 2 ? finish(&state, .badStep) : look(&state)
        case let .failed(end):
            return finish(&state, end)
        }
    }

    /// Every step of a reply passes all of this by itself.
    private func take(_ state: inout State, _ proposal: Proposal) -> Effect<Action> {
        guard let look = state.last else { return finish(&state, .stopped) }
        state.stopWaiting()
        let reply = state.records.filter { $0.step.generation == state.generation }
        let step: ScreenGuideStep
        switch proposal.decision {
        case let .end(end):
            // The model said so before it could see what an uncertain step did.
            switch end {
            case .done, .cannot:
                if reply.contains(where: { $0.outcome == .unconfirmed }) { return self.look(&state) }
            default: break
            }
            return finish(&state, end)
        case let .automatic(proposed), let .confirm(proposed, _), let .handOver(proposed, _):
            step = proposed
        }
        // One look is good for one attempt per control.
        if reply.contains(where: { $0.step.elementID == step.elementID }) { return self.look(&state) }
        // A hand-over does nothing by itself; the user sees what is there.
        if let last = reply.last?.step, !ScreenGuideActBatch.mayFollow(step, after: last, in: look.observation) {
            if case .handOver = proposal.decision {} else { return self.look(&state) }
        }
        if state.attempts >= Self.maximumSteps { return finish(&state, .stepLimit) }
        guard state.remaining > .zero else { return finish(&state, .timeLimit) }
        guard preferences.allowsAct() else { return finish(&state, .notAllowed) }
        state.reason = proposal.reason
        let previous = state.records.last { ![.leftToUser, .notDone].contains($0.outcome) }
        // Pressing "5" twice in a calculator is fine, because the display changed in between.
        let repeats = look.unchanged > 0 && previous?.step.isSameRequest(as: step) == true
        switch proposal.decision {
        case .end:
            return .none
        case .automatic:
            return repeats ? finish(&state, .noProgress) : perform(&state, step)
        case .confirm(_, var warnings):
            if repeats { return finish(&state, .noProgress) }
            if state.records.contains(where: { $0.outcome == .unconfirmed && $0.step.isSameRequest(as: step) }) {
                warnings.append(.mayRepeat)
            }
            if state.isUnattended, preferences.runsStepsUnattended(isVoiceOverOn: speaker.isVoiceOverOn),
               ScreenGuideActPolicy.runsUnattended(step, warnings: warnings, bundleID: look.observation.bundleID) {
                return preview(&state, step, look.observation)
            }
            return confirm(&state, step, warnings, look.observation)
        case let .handOver(_, reason):
            state.dropReply()
            state.stage = .handingOver(step, reason)
            return .merge(.cancel(id: CancelID.request), wait(step.id))
        }
    }

    func confirm(
        _ state: inout State, _ step: ScreenGuideStep, _ warnings: [ScreenGuideActWarning], _ observation: ScreenGuideObservation
    ) -> Effect<Action> {
        state.stage = .confirming(step, warnings)
        state.isArmed = false
        return wait(step.id, windowID: observation.windowID, frame: observation.windowFrame)
    }

    /// Shows the step long enough to stop it. A window that moves makes it out of date, as while confirming.
    private func preview(_ state: inout State, _ step: ScreenGuideStep, _ observation: ScreenGuideObservation) -> Effect<Action> {
        state.stage = .previewing(step)
        state.isArmed = false
        let time = step.index == 0 ? Self.previewTime : Self.followingPreviewTime
        return .run { [clock, screen] send in
            let previewTime = screenGuideStopwatch(clock)
            defer {
                var timings = ScreenGuideTimings()
                timings.add(.preview, previewTime())
                Logger.screenGuide.info("Act step timings: \(timings.summary, privacy: .public)")
            }
            var left = time
            while left > .zero {
                let pause = min(left, Self.watchInterval)
                try await clock.sleep(for: pause)
                left -= pause
                if await screen.windowFrame(observation.windowID) != observation.windowFrame {
                    return await send(.targetMoved(step.id))
                }
            }
            await send(.previewEnded(step.id))
        }
        .cancellable(id: CancelID.step, cancelInFlight: true)
    }

    func perform(_ state: inout State, _ step: ScreenGuideStep) -> Effect<Action> {
        guard let run = state.run else { return finish(&state, .stopped) }
        state.stage = .performing(step)
        state.isArmed = false
        return .merge(
            .run { [act, clock] send in
                var result = ScreenGuideStepResult.skipped
                let elapsed = await clock.measure { result = await act.perform(run, step) }
                await send(.performed(step.id, result, elapsed))
            },
            .run { [clock] send in
                try await clock.sleep(for: Self.performLimit)
                await send(.outOfTime(step.id))
            }
        )
        .cancellable(id: CancelID.step, cancelInFlight: true)
    }

    func performed(_ state: inout State, _ step: ScreenGuideStep, _ result: ScreenGuideStepResult) -> Effect<Action> {
        switch result {
        case let .performed(outcome), let .unanswered(outcome):
            let wasAnswered = if case .performed = result { true } else { false }
            state.records.append(ScreenGuideActRecord(step: step, outcome: outcome, wasAnswered: wasAnswered))
            if let end = state.pendingEnd { return finish(&state, end) }
            return ScreenGuideActBatch.continues(after: step.operation, outcome: outcome, wasAnswered: wasAnswered)
                ? next(&state) : look(&state)
        case let .refused(block):
            return finish(&state, state.pendingEnd ?? .blocked(block))
        case let .handOver(reason):
            if let end = state.pendingEnd { return finish(&state, end) }
            state.dropReply()
            state.stage = .handingOver(step, reason)
            return .merge(.cancel(id: CancelID.request), wait(step.id))
        case .stale:
            return state.pendingEnd.map { finish(&state, $0) } ?? look(&state)
        case .skipped:
            state.records.append(ScreenGuideActRecord(step: step, outcome: .notDone))
            return finish(&state, state.pendingEnd ?? .stopped)
        }
    }

    /// The model request ends at once. The call that is under way ends by itself; its result is still reported.
    func stop(_ state: inout State, _ end: ScreenGuideActEnd) -> Effect<Action> {
        guard state.isRunning, state.pendingEnd == nil else { return .none }
        if case .performing = state.stage {
            if let run = state.run { act.stop(run) }
            state.pendingEnd = end
            state.dropReply()
            return .cancel(id: CancelID.request)
        }
        return finish(&state, end)
    }

    func finish(_ state: inout State, _ end: ScreenGuideActEnd) -> Effect<Action> {
        if let run = state.run { act.stop(run) }
        state.run = nil
        state.last = nil
        state.pendingEnd = nil
        state.waitingSince = nil
        state.dropReply()
        state.isArmed = false
        state.stage = .finished(end)
        // After a stop, silence is what was asked for.
        let isSilent = end == .stopped || !preferences.speaksReplies() || speaker.isVoiceOverOn()
        let summary = ScreenGuideActReport.summary(end, records: state.records)
        return .merge(
            .cancel(id: CancelID.request), .cancel(id: CancelID.step),
            isSilent ? .none : .run { [speaker] _ in await speaker.speak(summary) }.cancellable(id: CancelID.speech)
        )
    }

    /// Arms the button, then waits for the user. With a frame, a window that moves makes the step out of date.
    private func wait(_ id: ScreenGuideStep.ID, windowID: UInt32? = nil, frame: CGRect? = nil) -> Effect<Action> {
        .run { [clock, screen] send in
            try await clock.sleep(for: ScreenGuideFeature.armDelay)
            await send(.armed(id))
            guard let windowID else {
                try await clock.sleep(for: Self.handOverLimit)
                return await send(.expired(id))
            }
            for _ in 0..<Int(Self.confirmationLimit / Self.watchInterval) {
                try await clock.sleep(for: Self.watchInterval)
                if await screen.windowFrame(windowID) != frame { return await send(.targetMoved(id)) }
            }
            await send(.expired(id))
        }
        .cancellable(id: CancelID.step, cancelInFlight: true)
    }
}
