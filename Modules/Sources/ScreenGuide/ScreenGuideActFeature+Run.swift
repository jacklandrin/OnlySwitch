import ComposableArchitecture
import Extensions
import Foundation
import os

extension ScreenGuideActFeature {
    func arm(_ generation: Int) -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: ScreenGuideFeature.armDelay)
            await send(.armed(generation))
        }
        .cancellable(id: CancelID.wait, cancelInFlight: true)
    }

    func look(_ state: inout State) -> Effect<Action> {
        guard let run = state.run else { return finish(&state, .stopped) }
        if state.attempts >= Self.maximumSteps || state.generation >= Self.maximumLooks { return finish(&state, .stepLimit) }
        guard state.remaining > .zero else { return finish(&state, .timeLimit) }
        state.generation += 1
        state.stage = .looking
        state.isArmed = false
        state.reason = ""
        let request = ScreenGuideActLooker.Request(
            run: run, generation: state.generation, context: state.context, goal: state.goal,
            records: state.records, last: state.last
        )
        let looker = ScreenGuideActLooker(act: act, model: model, preferences: preferences, clock: clock)
        return .merge(
            .cancel(id: CancelID.wait),
            .merge(
                .run { [clock] send in
                    var result: Result<Look, ScreenGuideActEnd> = .failure(.stopped)
                    let elapsed = await clock.measure { result = await looker.look(request) }
                    await send(.looked(request.generation, result, elapsed))
                },
                timer(request.generation, min(Self.lookLimit, state.remaining))
            )
            .cancellable(id: CancelID.work, cancelInFlight: true)
        )
    }

    func decide(_ state: inout State, _ look: Look) -> Effect<Action> {
        // A button seldom changes itself. What it did shows in the window.
        if let index = state.records.indices.last, state.records[index].outcome == .unconfirmed, look.unchanged == 0,
           [.press, .choose].contains(state.records[index].step.operation) {
            state.records[index].outcome = .windowChanged
        }
        let previous = state.records.last { ![.leftToUser, .notDone].contains($0.outcome) }
        state.last = look
        state.reason = look.reason
        /// Pressing "5" twice in a calculator is fine, because the display changed in between.
        func repeats(_ step: ScreenGuideStep) -> Bool {
            look.unchanged > 0 && previous?.step.isSameRequest(as: step) == true
        }
        switch look.decision {
        case let .end(end):
            return finish(&state, end)
        case let .automatic(step):
            return repeats(step) ? finish(&state, .noProgress) : perform(&state, step)
        case .confirm(let step, var warnings):
            if repeats(step) { return finish(&state, .noProgress) }
            if state.records.contains(where: { $0.outcome == .unconfirmed && $0.step.isSameRequest(as: step) }) {
                warnings.append(.mayRepeat)
            }
            if state.isUnattended, preferences.runsStepsUnattended(isVoiceOverOn: speaker.isVoiceOverOn),
               ScreenGuideActPolicy.runsUnattended(step, warnings: warnings, bundleID: look.observation.bundleID) {
                return preview(&state, step, look.observation)
            }
            return confirm(&state, step, warnings, look.observation)
        case let .handOver(step, reason):
            state.stage = .handingOver(step, reason)
            return wait(step.generation)
        }
    }

    func confirm(
        _ state: inout State, _ step: ScreenGuideStep, _ warnings: [ScreenGuideActWarning], _ observation: ScreenGuideObservation
    ) -> Effect<Action> {
        state.stage = .confirming(step, warnings)
        state.isArmed = false
        return wait(step.generation, windowID: observation.windowID, frame: observation.windowFrame)
    }

    /// Shows the step long enough to stop it. A window that moves makes it out of date, as while confirming.
    private func preview(_ state: inout State, _ step: ScreenGuideStep, _ observation: ScreenGuideObservation) -> Effect<Action> {
        state.stage = .previewing(step)
        return .run { [clock, screen] send in
            let previewTime = screenGuideStopwatch(clock)
            defer {
                var timings = ScreenGuideTimings()
                timings.add(.preview, previewTime())
                Logger.screenGuide.info("Act step timings: \(timings.summary, privacy: .public)")
            }
            for _ in 0..<Int(Self.previewTime / Self.watchInterval) {
                try await clock.sleep(for: Self.watchInterval)
                if await screen.windowFrame(observation.windowID) != observation.windowFrame {
                    return await send(.targetMoved(step.generation))
                }
            }
            await send(.previewEnded(step.generation))
        }
        .cancellable(id: CancelID.wait, cancelInFlight: true)
    }

    func perform(_ state: inout State, _ step: ScreenGuideStep) -> Effect<Action> {
        guard let run = state.run else { return finish(&state, .stopped) }
        state.stage = .performing(step)
        state.isArmed = false
        return .merge(
            .cancel(id: CancelID.wait),
            .merge(
                .run { [act, clock] send in
                    var result = ScreenGuideStepResult.skipped
                    let elapsed = await clock.measure { result = await act.perform(run, step) }
                    await send(.performed(step.generation, result, elapsed))
                },
                timer(step.generation, Self.performLimit)
            )
            .cancellable(id: CancelID.work, cancelInFlight: true)
        )
    }

    func performed(_ state: inout State, _ step: ScreenGuideStep, _ result: ScreenGuideStepResult) -> Effect<Action> {
        switch result {
        case let .performed(outcome):
            state.records.append(ScreenGuideActRecord(step: step, outcome: outcome))
        case let .refused(block):
            return finish(&state, state.pendingEnd ?? .blocked(block))
        case let .handOver(reason):
            guard state.pendingEnd == nil else { break }
            state.stage = .handingOver(step, reason)
            return .merge(.cancel(id: CancelID.work), wait(step.generation))
        case .stale:
            break
        case .skipped:
            state.records.append(ScreenGuideActRecord(step: step, outcome: .notDone))
            return finish(&state, state.pendingEnd ?? .stopped)
        }
        return state.pendingEnd.map { finish(&state, $0) } ?? look(&state)
    }

    /// The call that is under way ends by itself; its result is still reported.
    func stop(_ state: inout State, _ end: ScreenGuideActEnd) -> Effect<Action> {
        guard state.isRunning, state.pendingEnd == nil else { return .none }
        if case .performing = state.stage {
            if let run = state.run { act.stop(run) }
            state.pendingEnd = end
            return .none
        }
        return finish(&state, end)
    }

    func finish(_ state: inout State, _ end: ScreenGuideActEnd) -> Effect<Action> {
        if let run = state.run { act.stop(run) }
        state.run = nil
        state.last = nil
        state.pendingEnd = nil
        state.isArmed = false
        state.stage = .finished(end)
        // After a stop, silence is what was asked for.
        let isSilent = end == .stopped || !preferences.speaksReplies() || speaker.isVoiceOverOn()
        let summary = ScreenGuideActReport.summary(end, records: state.records)
        return .merge(
            .cancel(id: CancelID.work), .cancel(id: CancelID.wait),
            isSilent ? .none : .run { [speaker] _ in await speaker.speak(summary) }.cancellable(id: CancelID.speech)
        )
    }

    private func timer(_ generation: Int, _ limit: Duration) -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: limit)
            await send(.outOfTime(generation))
        }
    }

    /// Arms the button, then waits for the user. With a frame, a window that moves makes the step out of date.
    private func wait(_ generation: Int, windowID: UInt32? = nil, frame: CGRect? = nil) -> Effect<Action> {
        .run { [clock, screen] send in
            try await clock.sleep(for: ScreenGuideFeature.armDelay)
            await send(.armed(generation))
            guard let windowID else {
                try await clock.sleep(for: Self.handOverLimit)
                return await send(.expired(generation))
            }
            for _ in 0..<Int(Self.confirmationLimit / Self.watchInterval) {
                try await clock.sleep(for: Self.watchInterval)
                if await screen.windowFrame(windowID) != frame { return await send(.targetMoved(generation)) }
            }
            await send(.expired(generation))
        }
        .cancellable(id: CancelID.wait, cancelInFlight: true)
    }
}
