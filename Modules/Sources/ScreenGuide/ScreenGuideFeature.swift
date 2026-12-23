import ComposableArchitecture
import CoreGraphics
import Foundation

@Reducer
public struct ScreenGuideFeature {
    /// Local models may need to load first.
    static let timeout: Duration = .seconds(120)
    private static let highlightChecks = 40
    private static let highlightInterval: Duration = .milliseconds(500)

    public enum Phase: Equatable, Sendable {
        case needsModel
        case needsConsent(ScreenGuideDestination)
        case needsScreenRecording
        case asking
        case thinking
        case answered(String)
        case failed(ScreenGuideFailure)
    }

    public struct Resolution: Equatable, Sendable {
        var answer: String
        var highlight: CGRect?
        var windowFrame: CGRect?
    }

    @ObservableState
    public struct State: Equatable {
        /// Non-nil while the panel is shown.
        public var context: ScreenGuideContext?
        public var phase: Phase = .asking
        public var question = ""
        public var captureScope: ScreenGuideScope = .window
        /// Global top-left coordinates.
        public var highlight: CGRect?

        public init() {}
    }

    public enum Action: BindableAction, Equatable {
        case binding(BindingAction<State>)
        case invoked(ScreenGuideContext)
        case consentAccepted
        case allowRecordingTapped
        case openRecordingSettingsTapped
        case submitTapped
        case retryTapped
        case askAgainTapped
        case dismissTapped
        case resolved(Resolution)
        case failed(ScreenGuideFailure)
        case consentMissing
        case highlightExpired
    }

    private enum CancelID { case ask, highlight }

    @Dependency(\.continuousClock) var clock
    @Dependency(\.screenGuideModel) var model
    @Dependency(\.screenGuideScreen) var screen
    @Dependency(\.screenGuidePreferences) var preferences

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case let .invoked(context):
                state = State()
                state.context = context
                state.captureScope = context.windowID == nil ? .display : preferences.scope()
                state.phase = readiness()
                return stopEverything()

            case .consentAccepted:
                guard case let .needsConsent(destination) = state.phase else { return .none }
                preferences.recordConsent(destination.id)
                state.phase = readiness()
                return .none

            case .allowRecordingTapped:
                return .run { [screen] send in
                    await screen.requestScreenRecording()
                    await send(.retryTapped)
                }

            case .openRecordingSettingsTapped:
                return .run { [screen] _ in await screen.openScreenRecordingSettings() }

            case .retryTapped:
                // The permission request also ends here, by which time the user may have moved on.
                guard state.context != nil, state.phase != .thinking else { return .none }
                state.phase = readiness()
                return .none

            case .askAgainTapped:
                state.question = ""
                state.highlight = nil
                state.phase = readiness()
                return .cancel(id: CancelID.highlight)

            case .submitTapped:
                let question = state.question.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let context = state.context, state.phase == .asking, !question.isEmpty else { return .none }
                // The model, host or permission may have changed while the panel was open.
                state.phase = readiness()
                guard state.phase == .asking else { return .none }
                state.phase = .thinking
                return ask(question, context: context, scope: context.windowID == nil ? .display : state.captureScope)

            case let .resolved(resolution):
                guard state.phase == .thinking else { return .none }
                state.phase = .answered(resolution.answer)
                state.highlight = resolution.highlight
                let watch = resolution.highlight == nil
                    ? Effect.none
                    : watchHighlight(windowID: state.context?.windowID, frame: resolution.windowFrame)
                return .merge(.cancel(id: CancelID.ask), watch)

            case let .failed(failure):
                guard state.phase == .thinking else { return .none }
                state.phase = failure == .screenRecordingDenied ? .needsScreenRecording : .failed(failure)
                return .cancel(id: CancelID.ask)

            case .consentMissing:
                guard state.phase == .thinking else { return .none }
                state.phase = readiness()
                return .cancel(id: CancelID.ask)

            case .highlightExpired:
                state.highlight = nil
                return .cancel(id: CancelID.highlight)

            case .dismissTapped:
                state = State()
                return stopEverything()
            }
        }
    }

    private func readiness() -> Phase {
        guard let destination = model.destination() else { return .needsModel }
        guard preferences.hasConsent(destination.id) else { return .needsConsent(destination) }
        return screen.hasScreenRecording() ? .asking : .needsScreenRecording
    }

    private func stopEverything() -> Effect<Action> {
        .merge(.cancel(id: CancelID.ask), .cancel(id: CancelID.highlight))
    }

    private func ask(_ question: String, context: ScreenGuideContext, scope: ScreenGuideScope) -> Effect<Action> {
        // The timeout is its own effect, so work that ignores cancellation cannot delay it.
        .merge(
            .run { [model, preferences, screen] send in
                do {
                    let window = await Self.windowFrame(context, screen)
                    let capture = try await screen.capture(context, scope)
                    // Capturing takes a moment, in which the model, its host or the consent may have changed.
                    guard let destination = model.destination(), preferences.hasConsent(destination.id) else {
                        return await send(.consentMissing)
                    }
                    let text = try await model.ask(ScreenGuideModelRequest(
                        systemInstructions: ScreenGuidePrompt.systemInstructions(),
                        prompt: ScreenGuidePrompt.prompt(question: question, appName: context.appName),
                        jpeg: capture.jpeg
                    ))
                    try Task.checkCancellation()
                    let reply = try ScreenGuideReplyParser.parse(text)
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
    private func watchHighlight(windowID: UInt32?, frame: CGRect?) -> Effect<Action> {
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
