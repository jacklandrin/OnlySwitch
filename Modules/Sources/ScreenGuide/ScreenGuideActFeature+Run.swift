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

    /// The first look, unless the question's reply named an app to open first. That one is an ordinary step, taken before
    /// anything is read or sent.
    func begin(_ state: inout State) -> Effect<Action> {
        guard let name = state.startApp, preferences.allowsAppControl(),
              !(state.hasApp && name.caseInsensitiveCompare(state.context.appName) == .orderedSame)
        else { return look(&state) }
        state.generation += 1
        state.stage = .looking
        state.destinationID = destinationID()
        // Nothing was read, so only app steps are possible.
        state.last = Look(observation: .empty, unchanged: 0, wasRead: false)
        state.replyEnd = .complete(wantsPicture: false)
        state.summary = ScreenGuideActReplySummary(steps: 1, taken: 0, end: .complete, hasPicture: false, controls: 0)
        let decision = ScreenGuideActStepValidator.decide(
            ScreenGuideModelStep(kind: .openApp(name)), in: .empty, generation: state.generation, targetPID: state.context.pid
        )
        return take(&state, Proposal(index: 0, decision: decision, reason: ""))
    }

    func destinationID() -> String? { (preferences.actModel() ?? model.selected()).flatMap { model.destinationOf($0)?.id } }

    /// Reads the window again. What was left of the last reply is dropped, and its request ends.
    func look(_ state: inout State) -> Effect<Action> {
        guard let run = state.run else { return finish(&state, .stopped) }
        state.stopWaiting()
        // A step was taken, so the reply was a good one, unless a bad line followed.
        if let taken = state.summary?.taken, taken > 0, state.replyEnd != .badLine { state.badRepliesInARow = 0 }
        report(&state)
        state.dropReply()
        state.isSuperseded = false
        if state.attempts >= Self.maximumSteps || state.looks >= Self.maximumLooks { return finish(&state, .stepLimit) }
        guard state.remaining > .zero else { return finish(&state, .timeLimit) }
        state.generation += 1
        state.stage = .looking
        state.isModelBusy = false
        state.isArmed = false
        state.reason = ""
        // Time the user takes to speak is not working time.
        if !state.isHolding { state.waitingSince = Stopwatch(elapsed: screenGuideStopwatch(clock)) }
        state.summary = ScreenGuideActReplySummary(steps: 0, taken: 0, end: .complete, hasPicture: false, controls: 0)
        let request = ScreenGuideActLooker.Request(
            run: run, generation: state.generation, context: state.context, messages: state.messages,
            records: state.records, last: state.last?.wasRead == true ? state.last : nil, wantsPicture: state.wantsPicture || state.pictureRequests[state.context.pid, default: 0] >= 2, remaining: state.remaining,
            isRepeating: state.circles.isRepeating, eraser: state.eraser, earlier: state.earlier
        )
        state.wantsPicture = false
        state.destinationID = destinationID()
        let looker = ScreenGuideActLooker(act: act, model: model, preferences: preferences, memory: memory, delegate: delegate, clock: clock)
        return .merge(
            .cancel(id: CancelID.step),
            .run { send in await looker.look(request, send: send) }
                .cancellable(id: CancelID.request, cancelInFlight: true)
        )
    }

    /// Nothing is in hand: the next step of the reply, or what its end says.
    func next(_ state: inout State) -> Effect<Action> {
        if !state.waiting.isEmpty {
            // While the user speaks or types, it waits.
            guard !state.isHolding else { return pause(&state) }
            return take(&state, state.waiting.removeFirst())
        }
        switch state.replyEnd {
        case nil:
            // Another step could not be taken, so there is nothing to wait for.
            if state.attempts >= Self.maximumSteps { return finish(&state, .stepLimit) }
            let effect = pause(&state)
            if state.waitingSince == nil, !state.isHolding { state.waitingSince = Stopwatch(elapsed: screenGuideStopwatch(clock)) }
            return effect
        case .complete:
            state.badRepliesInARow = 0
            return look(&state)
        case .badLine:
            // A bad reply is forgiven by looking again. Small models write one now and then.
            state.badReplies += 1
            state.badRepliesInARow += 1
            let isTooBad = state.badRepliesInARow >= 2 || state.badReplies >= Self.maximumBadReplies
            return isTooBad ? finish(&state, .badStep) : look(&state)
        case let .failed(end):
            return finish(&state, end)
        }
    }

    /// Nothing is in hand.
    private func pause(_ state: inout State) -> Effect<Action> {
        state.stage = .looking
        state.isArmed = false
        state.reason = ""
        return .cancel(id: CancelID.step)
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
            case .done, .cannot, .delegated:
                if reply.contains(where: { [.unconfirmed, .drawn].contains($0.outcome) }) { return self.look(&state) }
            default: break
            }
            return finish(&state, end)
        case let .fail(failed):
            state.stepMessage = state.messages.count
            if ScreenGuideActBatch.goesInCircles(failed, after: state.attempted) { return finish(&state, .noProgress) }
            state.circles.note(failed, in: look.observation)
            let outcome = failed.failure
            state.record(failed, outcome)
            state.summary?.taken += 1
            state.summary?.end = .outcome(outcome)
            return self.look(&state)
        case let .automatic(proposed), let .confirm(proposed, _), let .handOver(proposed, _):
            step = proposed
        }
        // One look is good for one attempt per control. The pointer and apps are not controls.
        if !step.operation.isPointer, !step.operation.isAppStep,
           reply.contains(where: { $0.step.elementID == step.elementID }) {
            state.summary?.end = .repeatedControl
            return self.look(&state)
        }
        // A hand-over does nothing by itself; the user sees what is there.
        if let last = reply.last?.step, !ScreenGuideActBatch.mayFollow(step, after: last, in: look.observation) {
            if case .handOver = proposal.decision {} else {
                state.summary?.end = .mayNotFollow
                return self.look(&state)
            }
        }
        if state.attempts >= Self.maximumSteps { return finish(&state, .stepLimit) }
        guard state.remaining > .zero else { return finish(&state, .timeLimit) }
        guard preferences.allowsAct(), !step.operation.isAppStep || preferences.allowsAppControl()
        else { return finish(&state, .notAllowed) }
        state.reason = proposal.reason
        state.stepMessage = state.messages.count
        state.summary?.taken += 1
        let attempted = state.attempted
        // Pressing "5" twice in a calculator is fine, because the display changed in between.
        var repeats = look.unchanged > 0 && attempted.last?.step.isSameRequest(as: step) == true
        // Opening an app that shows no window once more makes many of them show one.
        if case .openApp = step.operation, !look.observation.hasApp {
            repeats = attempted.suffix(2).count { $0.step.operation == step.operation } == 2
        }
        repeats = repeats || ScreenGuideActBatch.goesInCircles(step, after: attempted)
        // What is handed over is not done by the run.
        if case .confirm = proposal.decision {
            repeats = state.circles.isStuck(taking: step, in: look.observation) || repeats
        } else {
            state.circles.note(step, in: look.observation)
        }
        switch proposal.decision {
        case .end, .fail:
            return .none
        case .automatic:
            return repeats ? finish(&state, .noProgress) : perform(&state, step)
        case .confirm(_, var warnings):
            if repeats { return finish(&state, .noProgress) }
            if ScreenGuideActBatch.isEqualsKey(step, in: look.observation) { warnings.removeAll { $0 == .defaultButton } }
            if case .draw = step.operation, state.eraser.mayErase(after: state.records, messages: state.messages, pid: step.facts.pid) { warnings.append(.deletes) }
            if state.records.contains(where: { $0.outcome == .unconfirmed && $0.step.isSameRequest(as: step) }) {
                warnings.append(.mayRepeat)
            }
            if state.isUnattended, !state.needsHand(step), preferences.runsStepsUnattended(isVoiceOverOn: speaker.isVoiceOverOn),
               ScreenGuideActPolicy.runsUnattended(step, warnings: warnings, bundleID: look.observation.bundleID) {
                return preview(&state, step, look.observation)
            }
            let effect = confirm(&state, step, warnings, look.observation)
            ScreenGuideActLog.waits(state.stage)
            return effect
        case let .handOver(_, reason):
            state.dropReply()
            state.summary?.end = .handedOver
            state.stage = .handingOver(step, reason)
            ScreenGuideActLog.waits(state.stage)
            return .merge(.cancel(id: CancelID.request), wait(step.id, limit: Self.handOverLimit))
        }
    }

    func confirm(
        _ state: inout State, _ step: ScreenGuideStep, _ warnings: [ScreenGuideActWarning], _ observation: ScreenGuideObservation
    ) -> Effect<Action> {
        state.stage = .confirming(step, warnings)
        state.isArmed = false
        // An app step depends on no window.
        let window = step.operation.isAppStep ? nil : (id: observation.windowID, frame: observation.windowFrame)
        return wait(step.id, watching: window, limit: Self.confirmationLimit)
    }

    /// Shows the step long enough to stop it. A window that moves makes it out of date, as while confirming.
    func preview(_ state: inout State, _ step: ScreenGuideStep, _ observation: ScreenGuideObservation) -> Effect<Action> {
        state.stage = .previewing(step)
        state.isArmed = false
        let time = state.hasShownStep ? Self.followingPreviewTime : Self.previewTime
        return .run { [clock, screen] send in
            let previewTime = screenGuideStopwatch(clock)
            defer {
                var timings = ScreenGuideTimings()
                timings.add(.preview, previewTime())
                Logger.screenGuide.notice("Act step timings: \(timings.summary, privacy: .public)")
            }
            var left = time
            while left > .zero {
                let pause = min(left, Self.watchInterval)
                try await clock.sleep(for: pause)
                left -= pause
                if !step.operation.isAppStep, await screen.windowFrame(observation.windowID) != observation.windowFrame {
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
        if step.operation.isAppStep {
            guard preferences.allowsAppControl() else { return finish(&state, .notAllowed) }
            return switchApp(state, step)
        }
        let limit = step.operation.isPointer ? Self.pointerLimit : Self.performLimit
        return .merge(
            .run { [act, clock] send in
                var result = ScreenGuideStepResult.skipped
                let elapsed = await clock.measure { result = await act.perform(run, step) }
                await send(.performed(step.id, result, elapsed))
            },
            .run { [clock] send in
                try await clock.sleep(for: limit)
                await send(.outOfTime(step.id))
            }
        )
        .cancellable(id: CancelID.step, cancelInFlight: true)
    }

    func performed(_ state: inout State, _ step: ScreenGuideStep, _ result: ScreenGuideStepResult) -> Effect<Action> {
        switch result {
        case let .performed(outcome), let .unanswered(outcome):
            let wasAnswered = if case .performed = result { true } else { false }
            state.record(step, outcome, wasAnswered: wasAnswered)
            if case .draw = step.operation, [.drawn, .unconfirmed].contains(outcome) { state.eraser.drew(after: state.records, message: state.stepMessage, pid: step.facts.pid) }
            if outcome == .drawn { state.circles = ScreenGuideActCircles() }
            if let end = state.pendingEnd { return finish(&state, end) }
            if ScreenGuideActBatch.continues(after: step.operation, outcome: outcome, wasAnswered: wasAnswered) { return next(&state) }
            state.summary?.end = .outcome(outcome)
            return look(&state)
        case .refused(.notCanvas):
            state.record(step, .notCanvas)
            if let end = state.pendingEnd { return finish(&state, end) }
            state.summary?.end = .outcome(.notCanvas)
            return look(&state)
        case .refused(.disabled):
            // It was enabled when the window was read.
            var disabled = step
            disabled.facts.isEnabled = false
            state.record(disabled, .failed)
            if let end = state.pendingEnd { return finish(&state, end) }
            state.summary?.end = .outcome(.failed)
            return look(&state)
        case let .refused(block):
            return finish(&state, state.pendingEnd ?? .blocked(block))
        case let .handOver(reason):
            if let end = state.pendingEnd { return finish(&state, end) }
            // Nothing was done, and the user has said something since.
            if state.isSuperseded { return look(&state) }
            state.dropReply()
            state.summary?.end = .handedOver
            state.stage = .handingOver(step, reason)
            ScreenGuideActLog.waits(state.stage)
            return .merge(.cancel(id: CancelID.request), wait(step.id, limit: Self.handOverLimit))
        case .userTookOver:
            // Some of it may have been done.
            state.record(step, .unconfirmed)
            return finish(&state, state.pendingEnd ?? .userTookOver)
        case let .switched(outcome, context):
            return switched(&state, step, outcome, context)
        case .stale:
            state.summary?.end = .stale
            return state.pendingEnd.map { finish(&state, $0) } ?? look(&state)
        case .skipped:
            state.record(step, .notDone)
            return finish(&state, state.pendingEnd ?? .stopped)
        }
    }

    /// The model request ends at once. The call that is under way ends by itself; its result is still reported.
    func stop(_ state: inout State, _ end: ScreenGuideActEnd) -> Effect<Action> {
        guard state.isRunning, state.pendingEnd == nil else { return .none }
        if case let .performing(step) = state.stage {
            // Waiting for an app to open changes nothing any more, so the run ends at once.
            if step.operation.isAppStep {
                state.record(step, .unconfirmed, wasAnswered: false)
                return finish(&state, end)
            }
            if let run = state.run { act.stop(run) }
            state.pendingEnd = end
            state.dropReply()
            return .cancel(id: CancelID.request)
        }
        return finish(&state, end)
    }

    func finish(_ state: inout State, _ end: ScreenGuideActEnd) -> Effect<Action> {
        ScreenGuideActLog.ended(end, in: state)
        if let run = state.run { act.stop(run) }
        state.run = nil
        state.last = nil
        state.circles = ScreenGuideActCircles()
        state.pendingEnd = nil
        state.waitingSince = nil
        if state.summary != nil, end == .stopped { state.summary?.end = .stopped }
        report(&state)
        state.dropReply()
        state.isArmed = false
        state.isHolding = false
        state.stage = .finished(end)
        // After a stop, silence is what was asked for.
        let isSilent = end == .stopped || !preferences.speaksReplies() || speaker.isVoiceOverOn()
        let summary = ScreenGuideActReport.summary(end, records: state.records)
        return .merge(
            .cancel(id: CancelID.request), .cancel(id: CancelID.step), .cancel(id: CancelID.hold),
            isSilent ? .none : .run { [speaker] _ in await speaker.speak(summary) }.cancellable(id: CancelID.speech)
        )
    }

    /// Arms the button, then waits for the user. With a window, one that moves makes the step out of date.
    func wait(_ id: ScreenGuideStep.ID, watching window: (id: UInt32, frame: CGRect)? = nil, limit: Duration) -> Effect<Action> {
        .run { [clock, screen] send in
            try await clock.sleep(for: ScreenGuideFeature.armDelay)
            await send(.armed(id))
            guard let window else {
                try await clock.sleep(for: limit)
                return await send(.expired(id))
            }
            for _ in 0..<Int(limit / Self.watchInterval) {
                try await clock.sleep(for: Self.watchInterval)
                if await screen.windowFrame(window.id) != window.frame { return await send(.targetMoved(id)) }
            }
            await send(.expired(id))
        }
        .cancellable(id: CancelID.step, cancelInFlight: true)
    }
}
