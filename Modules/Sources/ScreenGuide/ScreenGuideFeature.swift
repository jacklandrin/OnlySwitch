import ComposableArchitecture
import CoreGraphics
import Foundation

@Reducer
public struct ScreenGuideFeature {
    public enum Phase: Equatable, Sendable {
        case needsModel
        case needsConsent(ScreenGuideDestination)
        case needsScreenRecording
        case needsMicrophone(ScreenGuideMicrophoneAccess)
        case speechUnsupported
        case needsSpeechDownload(ScreenGuideSpeechLocale)
        case downloadingSpeech(Double)
        case asking
        case listening(ScreenGuideListening)
        /// Released; waiting for the last words.
        case transcribing(String)
        case thinking
        case answered(String)
        case failed(ScreenGuideFailure)
        case voiceFailed(ScreenGuideVoiceFailure)

        public var isListening: Bool { if case .listening = self { true } else { false } }
    }

    public struct Resolution: Equatable, Sendable {
        var answer: String
        var highlight: CGRect?
        var windowFrame: CGRect?
        var actions: [ScreenGuideAction] = []
        var offersAct = false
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
        /// Switch changes waiting for, or after, the user's confirmation.
        public var plan: ScreenGuideActionPlan?
        /// An offered, running or finished run in the front app.
        public var act: ScreenGuideActFeature.State?
        var isTalkKeyDown = false
        var isHeldLongEnough = false
        /// The Mac slept or was locked while the answer was on its way, so it must not be read aloud.
        var staysSilent = false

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
        case voice(VoiceAction)
        case plan(PlanAction)
        case act(ScreenGuideActFeature.Action)
    }

    enum CancelID { case ask, highlight, voice, voiceTimer, speech, plan }

    @Dependency(\.continuousClock) var clock
    @Dependency(\.screenGuideModel) var model
    @Dependency(\.screenGuideScreen) var screen
    @Dependency(\.screenGuidePreferences) var preferences
    @Dependency(\.screenGuideVoice) var voice
    @Dependency(\.screenGuideSpeaker) var speaker
    @Dependency(\.screenGuideSwitches) var switches
    @Dependency(\.screenGuideAct) var act

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case let .invoked(context):
                begin(&state, context)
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
                guard state.context != nil else { return .none }
                switch state.phase {
                case .thinking, .listening, .transcribing, .answered: return .none
                default: state.phase = readiness()
                }
                return .cancel(id: CancelID.voice)

            case .askAgainTapped:
                guard state.plan?.stage != .running, state.act?.isRunning != true else { return .none }
                state.question = ""
                state.highlight = nil
                state.plan = nil
                state.act = nil
                state.phase = readiness()
                return .merge(.cancel(id: CancelID.highlight), .cancel(id: CancelID.speech), .cancel(id: CancelID.plan))

            case .submitTapped:
                guard state.phase == .asking else { return .none }
                return submit(&state)

            case let .resolved(resolution):
                guard state.phase == .thinking else { return .none }
                state.phase = .answered(resolution.answer)
                state.highlight = resolution.highlight
                state.plan = resolution.actions.isEmpty ? nil : ScreenGuideActionPlan(resolution.actions)
                if resolution.offersAct, let context = state.context {
                    // The user's own words. Nothing the model or the screen says becomes the goal.
                    state.act = ScreenGuideActFeature.State(
                        context: context, goal: state.question.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }
                return .merge(
                    .cancel(id: CancelID.ask),
                    resolution.highlight == nil
                        ? .none : watchHighlight(windowID: state.context?.windowID, frame: resolution.windowFrame),
                    state.plan == nil ? .none : armPlan(),
                    state.act == nil ? .none : .send(.act(.appeared)),
                    state.staysSilent || state.act != nil ? .none : speak(resolution.answer)
                )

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
                // The first press stops a run and leaves its report on screen; the next one closes it.
                if state.act?.isRunning == true { return .send(.act(.stopTapped)) }
                state = State()
                return stopEverything()

            case let .voice(action):
                return reduceVoice(&state, action)

            case let .plan(action):
                return reducePlan(&state, action)

            case .act(.declineTapped):
                state.act = nil
                return .none

            case .act:
                return .none
            }
        }
        .ifLet(\.act, action: \.act) { ScreenGuideActFeature() }
    }

    func begin(_ state: inout State, _ context: ScreenGuideContext) {
        state = State()
        state.context = context
        state.captureScope = context.windowID == nil ? .display : preferences.scope()
        state.phase = readiness()
    }

    /// Typed and spoken questions both end here.
    func submit(_ state: inout State) -> Effect<Action> {
        let question = state.question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let context = state.context, !question.isEmpty else { return .none }
        // The model, host or permission may have changed while the panel was open.
        state.phase = readiness()
        guard state.phase == .asking else { return .none }
        state.phase = .thinking
        state.staysSilent = false
        return ask(question, context: context, scope: context.windowID == nil ? .display : state.captureScope)
    }

    func readiness() -> Phase {
        guard let destination = model.destination() else { return .needsModel }
        guard preferences.hasConsent(destination.id) else { return .needsConsent(destination) }
        return screen.hasScreenRecording() ? .asking : .needsScreenRecording
    }

    func stopEverything() -> Effect<Action> {
        .merge([CancelID.ask, .highlight, .voice, .voiceTimer, .speech, .plan].map { .cancel(id: $0) })
    }

    private func speak(_ answer: String) -> Effect<Action> {
        guard preferences.speaksReplies(), !speaker.isVoiceOverOn() else { return .none }
        return .run { [speaker] _ in await speaker.speak(answer) }
            .cancellable(id: CancelID.speech, cancelInFlight: true)
    }
}
