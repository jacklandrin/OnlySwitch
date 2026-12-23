import ComposableArchitecture

extension ScreenGuideTeachFeature {
    func look(_ state: inout State) -> Effect<Action> {
        guard state.generation < Self.maximumLooks else { return finish(&state, .stepLimit) }
        state.generation += 1
        state.stage = .looking
        state.highlight = nil
        let looker = ScreenGuideTeachLooker(teach: teach, screen: screen, model: model, preferences: preferences)
        return .merge(
            cancel([.watch, .wait, .speech]),
            .merge(
                .run { [generation = state.generation, goal = state.goal, steps = state.steps, id = state.destinationID] send in
                    await send(.looked(generation, await looker.look(goal: goal, steps: steps, destinationID: id)))
                },
                // Its own effect, so work that ignores cancellation cannot delay it.
                .run { [clock, generation = state.generation] send in
                    try await clock.sleep(for: Self.lookLimit)
                    await send(.outOfTime(generation))
                }
            )
            .cancellable(id: CancelID.look, cancelInFlight: true)
        )
    }

    func show(_ state: inout State, _ step: ScreenGuideTeachStep) -> Effect<Action> {
        if state.step?.isRepeated(by: step) == true {
            state.repeats += 1
            if state.repeats >= Self.maximumRepeats { return finish(&state, .noProgress) }
        } else {
            if state.steps.count >= Self.maximumSteps { return finish(&state, .stepLimit) }
            state.repeats = 1
            state.steps.append(step.instruction)
        }
        state.step = step
        state.stage = .showing(step)
        state.highlight = step.aim.highlight
        return .merge(
            cancel([.look]),
            .run { [teach, generation = state.generation] send in
                var watch = ScreenGuideTeachWatch(step)
                for await snapshot in teach.watch() {
                    switch watch.observe(snapshot) {
                    case .nothing: break
                    case let .moved(highlight): await send(.moved(generation, highlight))
                    case let .pause(pause): return await send(.pauseNeeded(generation, pause))
                    case .look: return await send(.changed(generation))
                    }
                }
            }
            .cancellable(id: CancelID.watch, cancelInFlight: true),
            after(Self.waitLimit, .expired(state.generation), id: .wait),
            speak(step.instruction)
        )
    }

    /// No picture is taken until Next, or for some pauses until another window is in front.
    func pause(_ state: inout State, _ pause: ScreenGuideTeachPause) -> Effect<Action> {
        state.stage = .paused(pause)
        state.highlight = nil
        return .merge(
            cancel([.look, .watch, .speech]),
            after(Self.waitLimit, .expired(state.generation), id: .wait),
            pause.endsByItself ? watchForWindow(state.generation) : .none
        )
    }

    private func watchForWindow(_ generation: Int) -> Effect<Action> {
        .run { [teach] send in
            var last: ScreenGuideTeachSurroundings?
            var quiet = 0
            for await snapshot in teach.watch() {
                let now = snapshot.surroundings
                quiet = now == last && ScreenGuideTeachPolicy.pause(in: now) == nil ? quiet + 1 : 0
                last = now
                if quiet >= ScreenGuideTeachWatch.quiet { return await send(.changed(generation)) }
            }
        }
        .cancellable(id: CancelID.watch, cancelInFlight: true)
    }

    func finish(_ state: inout State, _ end: ScreenGuideTeachEnd) -> Effect<Action> {
        state.stage = .finished(end)
        state.highlight = nil
        let effects = cancel(CancelID.allCases)
        // After a stop, silence is what was asked for.
        return end == .stopped ? effects : .concatenate(effects, speak(ScreenGuideTeachReport.summary(end)))
    }

    private func speak(_ text: String) -> Effect<Action> {
        guard preferences.speaksReplies(), !speaker.isVoiceOverOn() else { return .none }
        return .run { [speaker] _ in await speaker.speak(text) }.cancellable(id: CancelID.speech, cancelInFlight: true)
    }

    private func cancel(_ ids: [CancelID]) -> Effect<Action> { .merge(ids.map { .cancel(id: $0) }) }

    func after(_ duration: Duration, _ action: Action, id: CancelID) -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: duration)
            await send(action)
        }
        .cancellable(id: id, cancelInFlight: true)
    }
}
