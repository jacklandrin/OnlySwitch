import ComposableArchitecture
import CoreGraphics
import Foundation

/// Simple commands, carried out without a model. Nothing is captured, sent or logged here, and whatever is not certain
/// goes to the model as the question it is.
extension ScreenGuideFeature {
    /// Nil when the question is to be asked right away.
    func instantly(_ state: inout State, _ question: String, _ context: ScreenGuideContext) -> Effect<Action>? {
        if let text = ScreenGuideMemoryWords.text(in: question) {
            state.phase = .instant("")
            state.memory = ScreenGuideMemoryFeature.proposal(text, isOn: memory.isOn())
            return .merge(.cancel(id: CancelID.ask), .send(.memory(.appeared)))
        }
        switch ScreenGuideInstantCommand.match(question) {
        case let .open(name): return preferences.allowsAppControl() ? instantApp(.open, name, request: state.request) : nil
        case let .quit(name): return preferences.allowsAppControl() ? instantApp(.quit, name, request: state.request) : nil
        case let .scroll(up):
            guard preferences.allowsAct(), screen.hasAccessibility() else { return nil }
            state.isScrolling = true
            return instantScroll(up: up, context, request: state.request)
        case nil: return nil
        }
    }

    func finishInstant(
        _ state: inout State, request: Int, text: String, app: ScreenGuideAppFeature.State?
    ) -> Effect<Action> {
        guard request == state.request, state.phase == .thinking else { return .none }
        state.phase = .instant(text)
        state.isScrolling = false
        state.app = app
        let needsHand = state.asksByHand
        state.app?.needsHand = needsHand
        // Whoever unlocks the Mac may not be the one who asked.
        if state.forgetsReply, state.app != nil {
            state.app?.stage = .finished(ScreenGuideAppResult(.interrupted))
            state.app?.isMuted = true
        }
        return .merge(.cancel(id: CancelID.ask), state.app == nil ? .none : .send(.app(.appeared)))
    }

    func askInstead(_ state: inout State, request: Int) -> Effect<Action> {
        guard request == state.request, state.phase == .thinking, let context = state.context else { return .none }
        state.isScrolling = false
        guard !state.forgetsReply else {
            state.phase = readiness()
            return .cancel(id: CancelID.ask)
        }
        return ask(&state, state.question.trimmingCharacters(in: .whitespacesAndNewlines), context)
    }

    private func instantApp(_ operation: ScreenGuideAppRequest.Operation, _ name: String, request: Int) -> Effect<Action> {
        .run { [apps, switches] send in
            let candidates = await apps.candidates()
            let known = await switches.known()
            guard !Task.isCancelled else { return }
            guard !Self.isSwitch(name, among: known),
                  let app = ScreenGuideAppResolver.exact(name: name, among: candidates) else { return await send(.notInstant(request)) }
            // "End the music" and "end the call" read the same in some languages.
            if operation == .quit, Self.activityApps.contains(app.bundleID.lowercased()) { return await send(.notInstant(request)) }
            // Among itself only, so that no other app with this title can take its place. By its own title: the spoken name may be less than that.
            let stage = ScreenGuideAppFeature.stage(
                for: ScreenGuideAppRequest(operation: operation, name: app.title), question: app.title, among: [app]
            )
            await send(.instant(request, "", ScreenGuideAppFeature.State(operation: operation, stage: stage)))
        }
        .cancellable(id: CancelID.ask, cancelInFlight: true)
    }

    /// Apps named after what they do. Quitting these is left to the model, which can tell the app from the activity.
    private static let activityApps: Set<String> = [
        "com.apple.music", "com.apple.tv", "com.apple.podcasts", "com.apple.mobilephone", "com.apple.facetime",
        "com.apple.screensharing", "com.apple.voicememos", "com.apple.clock",
    ]

    /// "Dark Mode" may also be an app's name. The switch needs its plan and confirmation, so the model is asked.
    private static func isSwitch(_ name: String, among switches: [ScreenGuideSwitch]) -> Bool {
        let readings = Set(ScreenGuideAppResolver.readings(name))
        return switches.contains { item in
            // Also without the explanation in brackets.
            let short = item.modelName.prefix { $0 != "(" }
            return [item.title, item.modelName, String(short)].contains { readings.contains(ScreenGuideAppText($0)) }
        }
    }

    private func instantScroll(up: Bool, _ context: ScreenGuideContext, request: Int) -> Effect<Action> {
        let run = uuid()
        return .run { [act, screen] send in
            let front = await screen.frontContext() ?? context
            var result: ScreenGuideStepResult?
            if front.windowID != nil, await act.isAvailable(front), !Task.isCancelled {
                // Stopped the moment it is cancelled, and in every case once it is over.
                result = await withTaskCancellationHandler {
                    await Self.scroll(up: up, run: run, front, act: act)
                } onCancel: {
                    act.stop(run)
                }
                act.stop(run)
            }
            guard !Task.isCancelled else { return }
            // An attempt is told, whatever came of it: asking the model might scroll a second time.
            switch result {
            case let .performed(outcome), let .unanswered(outcome):
                await send(.instant(request, ScreenGuideStrings.text(outcome.messageKey), nil))
            // The wheel may have turned already.
            case .userTookOver:
                await send(.instant(request, ScreenGuideStrings.text(ScreenGuideStepOutcome.unconfirmed.messageKey), nil))
            case .stale, .refused, .handOver, .skipped, .switched, nil:
                await send(.notInstant(request))
            }
        }
        .cancellable(id: CancelID.ask, cancelInFlight: true)
    }

    /// Nil when nothing was attempted. The largest control in the window that can move by a page is the one meant.
    private static func scroll(
        up: Bool, run: UUID, _ context: ScreenGuideContext, act: ScreenGuideActClient
    ) async -> ScreenGuideStepResult? {
        guard let observation = try? await act.observe(run, 1, context), !Task.isCancelled else { return nil }
        let area = { (element: ScreenGuideActElement) -> CGFloat in
            let part = element.facts.frame.intersection(observation.windowFrame)
            return part.isNull ? 0 : part.width * part.height
        }
        let movable = observation.elements.filter { !$0.facts.isMenuItem && $0.facts.canPage(up: up) && area($0) > 0 }
        guard let largest = movable.max(by: { area($0) < area($1) }) else { return nil }
        // A web page may stand still around a list that fills most of it and says that it can move.
        let action = ScreenGuideElementFacts.pageAction(up: up)
        let list = movable.filter {
            $0.facts.actions.contains(action) && largest.facts.frame.contains($0.facts.frame) && area($0) * 2 > area(largest)
        }.max { area($0) < area($1) }
        let target = largest.facts.actions.contains(action) ? largest : list ?? largest
        return await act.perform(
            run, ScreenGuideStep(generation: 1, elementID: target.id, operation: .page(up: up), facts: target.facts)
        )
    }
}
