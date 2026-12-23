import ComposableArchitecture
import CoreGraphics

extension ScreenGuideFeature {
    /// Local models may need to load first.
    static let timeout: Duration = .seconds(120)
    private static let highlightChecks = 40
    private static let highlightInterval: Duration = .milliseconds(500)

    func ask(_ question: String, context: ScreenGuideContext, scope: ScreenGuideScope) -> Effect<Action> {
        // The timeout is its own effect, so work that ignores cancellation cannot delay it.
        .merge(
            .run { [act, model, preferences, screen, switches] send in
                do {
                    let window = await Self.windowFrame(context, screen)
                    let capture = try await screen.capture(context, scope)
                    let offered = preferences.allowsSwitchControl() ? await switches.offered() : []
                    let canAct = preferences.allowsAct() && context.windowID != nil && screen.hasAccessibility()
                        ? await act.isAvailable(context) : false
                    // Capturing takes a moment, in which the model, its host or the consent may have changed.
                    guard let destination = model.destination(), preferences.hasConsent(destination.id) else {
                        return await send(.consentMissing)
                    }
                    let text = try await model.ask(ScreenGuideModelRequest(
                        systemInstructions: ScreenGuidePrompt.systemInstructions(switches: offered, canAct: canAct),
                        prompt: ScreenGuidePrompt.prompt(question: question, appName: context.appName),
                        jpeg: capture.jpeg
                    ))
                    try Task.checkCancellation()
                    let reply = try ScreenGuideReplyParser.parse(text)
                    let actions = ScreenGuideActionValidator.validate(reply.actions, offered: offered)
                    guard actions.isEmpty else {
                        return await send(.resolved(Resolution(answer: reply.answer, actions: actions)))
                    }
                    if canAct, reply.offersAct {
                        return await send(.resolved(Resolution(answer: reply.answer, offersAct: true)))
                    }
                    await send(.resolved(await Self.resolve(
                        reply, capture: capture, capturedWindow: window, context: context, scope: scope, screen: screen
                    )))
                } catch is CancellationError {
                } catch {
                    await send(.failed(error as? ScreenGuideFailure ?? .requestFailed))
                }
            },
            .run { [clock] send in
                try await clock.sleep(for: Self.timeout)
                await send(.failed(.timedOut))
            }
        )
        .cancellable(id: CancelID.ask, cancelInFlight: true)
    }

    private static func resolve(
        _ reply: ScreenGuideReply, capture: ScreenGuideCapture, capturedWindow: CGRect?, context: ScreenGuideContext,
        scope: ScreenGuideScope, screen: ScreenGuideScreenClient
    ) async -> Resolution {
        guard let target = reply.target else { return Resolution(answer: reply.answer) }
        let elements = await screen.elements(context)
        // Read last: this is the frame the highlight must agree with.
        let windowFrame = await windowFrame(context, screen)
        // A window that is gone or covered has nothing to point at, whichever area was captured.
        if context.windowID != nil, windowFrame == nil { return Resolution(answer: reply.answer) }
        // In a picture of the whole display, a moved window cannot be told apart from the rest.
        if scope == .display, windowFrame != capturedWindow { return Resolution(answer: reply.answer) }
        guard let current = scope == .window ? windowFrame : capture.frame else { return Resolution(answer: reply.answer) }
        let highlight = ScreenGuideTargetResolver.highlight(
            for: target, elements: elements, captured: capture.frame, current: current
        )
        return Resolution(answer: reply.answer, highlight: highlight, windowFrame: windowFrame)
    }

    private static func windowFrame(_ context: ScreenGuideContext, _ screen: ScreenGuideScreenClient) async -> CGRect? {
        guard let windowID = context.windowID else { return nil }
        return await screen.windowFrame(windowID)
    }

    /// Removes the highlight after 20 seconds, or as soon as the window it points into changes.
    func watchHighlight(windowID: UInt32?, frame: CGRect?) -> Effect<Action> {
        .run { [clock, screen] send in
            for _ in 0..<Self.highlightChecks {
                try await clock.sleep(for: Self.highlightInterval)
                if let windowID, await screen.windowFrame(windowID) != frame { break }
            }
            await send(.highlightExpired)
        }
        .cancellable(id: CancelID.highlight, cancelInFlight: true)
    }
}
