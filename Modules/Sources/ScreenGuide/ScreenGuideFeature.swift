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
        /// The beginning of an answer that is still arriving.
        case answering(String)
        case answered(String)
        /// An answer that ended too soon, because of the failure or, without one, because the user stopped it.
        case incomplete(String, ScreenGuideFailure?)
        /// A simple command: no model was asked and nothing was sent. The text is empty where the app part tells the result.
        case instant(String)
        case failed(ScreenGuideFailure)
        case voiceFailed(ScreenGuideVoiceFailure)

        public var isListening: Bool { if case .listening = self { true } else { false } }
        /// A question is on its way or being answered.
        public var isWaitingForReply: Bool {
            switch self {
            case .thinking, .answering: true
            default: false
            }
        }
        /// The answer, complete or not.
        public var answer: String? {
            switch self {
            case let .answering(text), let .answered(text), let .incomplete(text, _), let .instant(text): text
            default: nil
            }
        }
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
        /// What the user says or types during a run.
        public var interjection: ScreenGuideInterjection?
        /// An offered, running or finished lesson.
        public var teach: ScreenGuideTeachFeature.State?
        /// An app to open or quit, or what came of it.
        public var app: ScreenGuideAppFeature.State?
        /// Something to remember or to forget.
        public var memory: ScreenGuideMemoryFeature.State?
        /// A task for a coding agent, to be read before it is created.
        public var delegate: ScreenGuideDelegateFeature.State?
        /// The answered questions of this conversation, oldest first.
        public var turns: [ScreenGuideTurn] = []
        /// What "go on" would mean. Ends with the conversation.
        var lastRun: ScreenGuideLastRun?
        /// What comes back when a press of the talk key was too short to be a question.
        var kept: Phase?
        var isTalkKeyDown = false
        var isHeldLongEnough = false
        /// The language of the latest recording.
        var spokenIn: String?
        /// Counts questions, also after the panel was closed, so that a late reply to an earlier one is ignored.
        var request = 0
        /// The Mac was locked while an answer was arriving. It is shown, but the next question does not carry it.
        var forgetsReply = false
        /// A scroll command is under way, which the lock screen stops instead of letting it finish.
        public var isScrolling = false
        /// How the phone's latest press is going.
        public internal(set) var remoteVoice: ScreenGuideRemoteVoice?
        /// Whose press the current recording comes from.
        var talker: ScreenGuideVoiceSource = .mac
        /// The latest press opened the panel.
        var opensPanel = false
        /// The microphone that stays open, while the user wants it.
        public internal(set) var open: ScreenGuideOpenListening?
        /// Why it did not start or has ended.
        public internal(set) var openNotice: ScreenGuideOpenNotice?
        /// Its effects are running. Survives `clear`, so that they are always ended.
        var isOpenLive = false
        /// Where the current question may go, set when the open microphone heard it.
        var askedTarget: ScreenGuideSessionTarget?

        public init() {}

        /// Something is being changed or taught. Nothing else may start.
        public var isBusy: Bool { plan?.stage == .running || act?.isRunning == true || teach?.isRunning == true || app?.isRunning == true || delegate?.stage == .creating }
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
        case newConversationTapped
        case dismissTapped
        case stopAnswerTapped
        /// These four carry the number of the question they belong to.
        case answerGrew(Int, String)
        case resolved(Int, Asked, Resolution)
        case failed(Int, ScreenGuideFailure)
        case consentMissing(Int)
        case highlightExpired
        /// A command was carried out without a model: the text of a scroll, or the app to open or quit.
        case instant(Int, String, ScreenGuideAppFeature.State?)
        /// The command was not certain after all, so the question goes to the model.
        case notInstant(Int)
        /// What is in front since an app was opened or quit.
        case frontRead(Int, ScreenGuideContext)
        case voice(VoiceAction)
        case open(OpenAction)
        case plan(PlanAction)
        case interjection(InterjectionAction)
        case act(ScreenGuideActFeature.Action)
        case teach(ScreenGuideTeachFeature.Action)
        case app(ScreenGuideAppFeature.Action)
        case memory(ScreenGuideMemoryFeature.Action)
        case delegate(ScreenGuideDelegateFeature.Action)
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
    @Dependency(\.screenGuideApps) var apps
    @Dependency(\.screenGuideMemory) var memory
    @Dependency(\.screenGuideDelegate) var delegate
    @Dependency(\.uuid) var uuid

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
                case .thinking, .answering, .listening, .transcribing, .answered, .instant: return .none
                default: state.phase = readiness()
                }
                return .cancel(id: CancelID.voice)

            case .askAgainTapped:
                guard !state.isBusy else { return .none }
                return askAgain(&state)

            case .newConversationTapped:
                guard !state.isBusy else { return .none }
                state.turns = []
                let effect = askAgain(&state)
                state.lastRun = nil
                state.delegate = nil
                return effect

            case .submitTapped:
                guard state.phase == .asking else { return .none }
                return submit(&state)

            case .stopAnswerTapped:
                guard case let .answering(text) = state.phase else { return .none }
                state.phase = .incomplete(text, nil)
                return .merge(.cancel(id: CancelID.ask), .cancel(id: CancelID.speech))

            case let .answerGrew(request, text):
                guard request == state.request, state.phase.isWaitingForReply else { return .none }
                state.phase = .answering(text)
                return .none

            case let .resolved(request, asked, resolution):
                guard request == state.request, state.phase.isWaitingForReply else { return .none }
                state.phase = .answered(resolution.answer)
                state.context = asked.context
                if !state.forgetsReply {
                    state.turns = ScreenGuideConversation.adding(
                        ScreenGuideTurn(question: asked.question, answer: resolution.answer, destinationID: asked.destinationID), to: state.turns
                    )
                }
                state.highlight = resolution.highlight
                state.plan = resolution.actions.isEmpty ? nil : ScreenGuideActionPlan(resolution.actions)
                // The model may have been changed meanwhile, or the Mac locked. "Go on" says nothing by itself then.
                let last = resolution.continues ? Self.continuable(state.lastRun, askedBy: asked.destinationID, model, preferences) : nil
                if resolution.offersAct, !resolution.continues || last != nil {
                    // The user's own words of this question, after those of the run it takes up. Nothing the model, the screen or
                    // an earlier answer says becomes the goal.
                    // Where every step is confirmed anyway, the offer says so.
                    state.act = ScreenGuideActFeature.State(
                        context: asked.context, goal: asked.question,
                        isUnattended: preferences.runsStepsUnattended(isVoiceOverOn: speaker.isVoiceOverOn)
                    )
                    state.act?.hasApp = asked.context.windowID != nil
                        && !ScreenGuideActPolicy.isDenied(bundleID: asked.context.bundleID, own: nil)
                    state.act?.startApp = resolution.startApp
                    state.act?.askedID = asked.destinationID
                    let quitsByHand = state.asksByHand
                    state.act?.quitsByHand = quitsByHand
                    if let last { state.act?.takeUp(last) }
                    // Nothing may move for whoever unlocks the Mac.
                    let forgets = state.forgetsReply
                    let mayStart = !forgets && !state.asksByHand
                    state.act?.mayStartItself = mayStart
                    state.act?.isForgotten = forgets
                } else if resolution.offersTeach {
                    state.teach = ScreenGuideTeachFeature.State(goal: asked.question)
                }
                state.app = resolution.app
                let needsHand = state.asksByHand
                state.app?.needsHand = needsHand
                // Whoever unlocks the Mac is neither asked nor shown the list.
                state.memory = state.forgetsReply ? nil : resolution.memory
                if !state.forgetsReply, let draft = resolution.delegate { state.delegate = .init(draft, messages: [asked.question]) }
                // Whoever unlocks the Mac may not be the one who asked.
                if state.forgetsReply, state.app != nil {
                    state.app?.stage = .finished(ScreenGuideAppResult(.interrupted))
                    state.app?.isMuted = true
                }
                return .merge(
                    .cancel(id: CancelID.ask),
                    resolution.highlight == nil
                        ? .none : watchHighlight(windowID: asked.context.windowID, frame: resolution.windowFrame),
                    state.plan == nil ? .none : armPlan(),
                    state.act == nil ? .none : .send(.act(.appeared)),
                    state.teach == nil ? .none : .send(.teach(.appeared)),
                    state.app == nil ? .none : .send(.app(.appeared)),
                    state.memory == nil ? .none : .send(.memory(.appeared)),
                    state.delegate == nil ? .none : .send(.delegate(.appeared))
                )

            case let .failed(request, failure):
                guard request == state.request, state.phase.isWaitingForReply else { return .none }
                if case let .answering(text) = state.phase {
                    // What was shown stays, marked as incomplete. Nothing else in such a reply is used.
                    state.phase = .incomplete(text, failure)
                } else {
                    state.phase = failure == .screenRecordingDenied ? .needsScreenRecording : .failed(failure)
                }
                // Each next sentence would fail too.
                if state.asksByHand, [.visionUnsupported, .missingCredentials, .noModel].contains(failure) { state.open = nil }
                return .merge(.cancel(id: CancelID.ask), .cancel(id: CancelID.speech))

            case let .consentMissing(request):
                guard request == state.request, state.phase.isWaitingForReply else { return .none }
                state.phase = readiness()
                // Dropped for good. Left in the field, it would also keep the microphone of the next session closed.
                if state.asksByHand { state.question = "" }
                return .merge(.cancel(id: CancelID.ask), .cancel(id: CancelID.speech))

            case let .instant(request, text, app):
                return finishInstant(&state, request: request, text: text, app: app)

            case let .notInstant(request):
                return askInstead(&state, request: request)

            case .highlightExpired:
                state.highlight = nil
                return .cancel(id: CancelID.highlight)

            case .dismissTapped:
                // The first press stops a run and leaves its report on screen; the next one closes it.
                if state.act?.isRunning == true { return .send(.act(.stopTapped)) }
                if state.teach?.isRunning == true { return .send(.teach(.stopTapped)) }
                clear(&state)
                return stopEverything()

            case let .voice(action):
                if case .pressed = action { state.openNotice = nil }
                // Before the reducer, which forgets the press.
                let isTap = isTap(state, action)
                let effect = reduceVoice(&state, action)
                if isTap { toggleOpen(&state) }
                if action == .interrupted { state.open = nil }
                return effect

            case let .open(action):
                return reduceOpen(&state, action)

            case let .plan(action):
                return reducePlan(&state, action)

            case let .interjection(action):
                return reduceInterjection(&state, action)

            case .act(.declineTapped):
                state.act = nil
                return .none

            case let .act(action):
                return followRun(&state, action)

            case .teach(.declineTapped):
                state.teach = nil
                return .none

            case .teach(.startTapped):
                guard state.teach?.isRunning == true else { return .none }
                // From here on the lesson points and speaks.
                state.highlight = nil
                return .merge(.cancel(id: CancelID.highlight), .cancel(id: CancelID.speech))

            case .teach:
                return .none

            case .app(.declineTapped):
                state.app = nil
                return .none

            case .app:
                return .none

            case .memory(.declineTapped):
                state.memory = nil
                return .none

            case .memory:
                return .none

            case .delegate(.declineTapped):
                state.delegate = nil
                return .none

            case .delegate:
                return .none

            case let .frontRead(request, context):
                guard request == state.request, state.context != nil, state.phase == .asking else { return .none }
                state.context = context
                state.captureScope = context.windowID == nil ? .display : preferences.scope()
                return .none
            }
        }
        .ifLet(\.act, action: \.act) { ScreenGuideActFeature() }
        .ifLet(\.teach, action: \.teach) { ScreenGuideTeachFeature() }
        .ifLet(\.app, action: \.app) { ScreenGuideAppFeature() }
        .ifLet(\.memory, action: \.memory) { ScreenGuideMemoryFeature() }
        .ifLet(\.delegate, action: \.delegate) { ScreenGuideDelegateFeature() }
        Reduce { state, action in
            followRemoteVoice(&state, action)
            return followOpen(&state)
        }
    }

    func clear(_ state: inout State) {
        let request = state.request
        // Kept, so that the follower can see that the recording has ended.
        let remoteVoice = state.remoteVoice
        let isOpenLive = state.isOpenLive
        state = State()
        state.request = request
        state.remoteVoice = remoteVoice
        state.isOpenLive = isOpenLive
    }

    func begin(_ state: inout State, _ context: ScreenGuideContext) {
        clear(&state)
        state.context = context
        state.captureScope = context.windowID == nil ? .display : preferences.scope()
        state.phase = readiness()
    }

    /// The next question may refer to the earlier ones. What was offered with the last answer is gone.
    private func askAgain(_ state: inout State) -> Effect<Action> {
        state.question = ""
        // Another app is in front now, so the choice of what to capture is about that one.
        let readsFront = state.app != nil
        removeOffers(&state)
        state.phase = readiness()
        let cancelled = Effect<Action>.merge([CancelID.ask, .highlight, .speech, .plan].map { .cancel(id: $0) })
        guard readsFront else { return cancelled }
        return .concatenate(cancelled, .run { [screen, request = state.request] send in
            if let front = await screen.frontContext() { await send(.frontRead(request, front)) }
        }
        .cancellable(id: CancelID.ask))
    }

    private func removeOffers(_ state: inout State) {
        state.highlight = nil
        state.plan = nil
        // Only an offer that was not taken leaves the run before it the last one.
        if let act = state.act, act.stage != .offered { state.lastRun = ScreenGuideLastRun(act) }
        state.act = nil
        state.interjection = nil
        state.teach = nil
        state.app = nil
        state.memory = nil
        if state.delegate?.isUnclear != true { state.delegate = nil }
        state.kept = nil
    }

    /// Typed and spoken questions both end here. The open microphone's also carry where they may go.
    func submit(_ state: inout State, askedTarget: ScreenGuideSessionTarget? = nil) -> Effect<Action> {
        state.openNotice = nil
        let question = state.question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let context = state.context, !question.isEmpty else { return .none }
        // The model, host or permission may have changed while the panel was open.
        state.phase = readiness()
        guard state.phase == .asking else { return .none }
        removeOffers(&state)
        state.phase = .thinking
        state.request += 1
        state.forgetsReply = false
        state.isScrolling = false
        state.askedTarget = askedTarget
        return instantly(&state, question, context) ?? ask(&state, question, context)
    }

    func ask(_ state: inout State, _ question: String, _ context: ScreenGuideContext) -> Effect<Action> {
        ask(
            question, request: state.request, context: context, scope: context.windowID == nil ? .display : state.captureScope,
            turns: state.turns, lastRun: state.lastRun, target: state.askedTarget
        )
    }

    func readiness() -> Phase {
        guard let destination = model.destination() else { return .needsModel }
        guard preferences.hasConsent(destination.id) else { return .needsConsent(destination) }
        // A run may ask another model, whose destination is named and agreed to on its own. Without
        // Accessibility there are no runs.
        if preferences.allowsAct(), let choice = preferences.actModel(), let other = model.destinationOf(choice),
           !preferences.hasConsent(other.id), screen.hasAccessibility() {
            return .needsConsent(other)
        }
        return screen.hasScreenRecording() ? .asking : .needsScreenRecording
    }

    func stopEverything() -> Effect<Action> {
        .merge([CancelID.ask, .highlight, .voice, .voiceTimer, .plan].map { .cancel(id: $0) } + [stopSpeech()])
    }

    /// Also the report of a run or a lesson that has ended, which stays on screen and may still be read aloud.
    func stopSpeech() -> Effect<Action> {
        .merge(
            .cancel(id: CancelID.speech), .cancel(id: ScreenGuideActFeature.CancelID.speech),
            .cancel(id: ScreenGuideTeachFeature.CancelID.speech), .cancel(id: ScreenGuideAppFeature.CancelID.speech)
        )
    }
}
