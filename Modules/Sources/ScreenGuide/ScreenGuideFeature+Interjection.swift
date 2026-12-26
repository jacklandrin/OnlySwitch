import ComposableArchitecture
import Extensions
import Foundation
import os

/// What the user says or types while a run goes on. There is one exactly as long as a run is running.
public struct ScreenGuideInterjection: Equatable, Sendable {
    public var text = ""
    /// While the talk key is down.
    public var listening: ScreenGuideListening?
    /// Released; waiting for the last words.
    public var isTranscribing = false
    public var failure: ScreenGuideVoiceFailure?
    /// The user clicked into the field. Only then may the panel have the keyboard during a run.
    public var isTyping = false
    /// A step that waits for the user.
    struct Waiting: Equatable, Sendable {
        var step: ScreenGuideStep.ID
        /// It had been shown long enough for its button to work. Otherwise the words were meant for what was there before.
        var wasArmed: Bool
        /// What the speech is recognised in.
        var locale: String?
    }
    /// The one that was shown when the talk key went down. Only that one can be agreed to.
    var waiting: Waiting?
    /// Something said to a step that was no clear answer to it.
    public struct Heard: Equatable, Sendable {
        var step: ScreenGuideStep.ID
        public var words: String
    }
    /// Shown until that step is over or the user speaks again.
    public internal(set) var heard: Heard?

    public init() {}
}

extension ScreenGuideFeature {
    @CasePathable
    public enum InterjectionAction: Equatable, Sendable {
        case textChanged(String)
        /// The field got or lost the keyboard.
        case typing(Bool)
        case sendTapped
    }

    func reduceInterjection(_ state: inout State, _ action: InterjectionAction) -> Effect<Action> {
        guard state.interjection != nil, state.act?.isRunning == true else { return .none }
        switch action {
        case let .textChanged(text):
            state.interjection?.text = text
            // Each letter gives the run another minute of waiting.
            return state.interjection?.isTyping == true ? .send(.act(.holding(true))) : .none

        case let .typing(isTyping):
            guard state.interjection?.isTyping != isTyping else { return .none }
            state.interjection?.isTyping = isTyping
            if isTyping { return .send(.act(.holding(true))) }
            return state.interjection?.listening == nil ? .send(.act(.holding(false))) : .none

        case .sendTapped:
            guard let text = state.interjection?.text, !text.allSatisfy(\.isWhitespace) else { return .none }
            state.interjection?.text = ""
            state.interjection?.isTyping = false
            return deliver(text, isHoldingOn: state.interjection?.listening != nil)
        }
    }

    /// The message goes first, so that no step of the old task starts in between.
    func deliver(_ text: String, isHoldingOn: Bool = false) -> Effect<Action> {
        let heard = Effect<Action>.send(.act(.heard(text)))
        return isHoldingOn ? heard : .concatenate(heard, .send(.act(.holding(false))))
    }

    /// After every action of a run: the interjection lives exactly as long as the run.
    func followRun(_ state: inout State, _ action: ScreenGuideActFeature.Action) -> Effect<Action> {
        // The sentence that offers the run may still be read aloud.
        let speech: Effect<Action> = action == .startTapped ? .cancel(id: CancelID.speech) : .none
        if state.act?.isRunning == true {
            if state.interjection == nil { state.interjection = ScreenGuideInterjection() }
            // Waiting ended by itself, so the keyboard goes back before any step goes on.
            if action == .holding(false) { state.interjection?.isTyping = false }
            if let heard = state.interjection?.heard, state.act?.isWaiting != true || state.act?.step?.id != heard.step {
                state.interjection?.heard = nil
            }
            return speech
        }
        guard let interjection = state.interjection else { return speech }
        state.interjection = nil
        var drafting = Effect<Action>.none
        if let act = state.act, case let .finished(.delegated(draft)) = act.stage {
            state.delegate = ScreenGuideDelegateFeature.State(draft, messages: act.messages)
            drafting = .send(.delegate(.appeared))
        }
        // Half a message is kept for the next question.
        if !interjection.text.allSatisfy(\.isWhitespace) { state.question = interjection.text }
        // What is still being said becomes a question of its own.
        guard let listening = interjection.listening else { return .merge(speech, drafting) }
        // An answer to a step that the user has stopped meanwhile is no question.
        if interjection.waiting != nil, state.act?.stage == .finished(.stopped) {
            return .merge(speech, .cancel(id: CancelID.voice), .cancel(id: CancelID.voiceTimer))
        }
        state.kept = switch state.phase {
        case .answered, .incomplete, .instant: state.phase
        default: nil
        }
        state.phase = interjection.isTranscribing ? .transcribing(listening.transcript) : .listening(listening)
        return .merge(speech, drafting, stopSpeech())
    }

    // MARK: Speaking

    /// The talk key during a run. The question, its answer and what is offered stay as they are.
    func interject(_ state: inout State) -> Effect<Action> {
        state.isTalkKeyDown = true
        state.isHeldLongEnough = false
        state.interjection?.failure = nil
        state.interjection?.heard = nil
        // The phone asks for its own microphone.
        let access = state.talker == .mac ? voice.microphone() : .allowed
        guard access == .allowed else {
            state.interjection?.failure = .recordingFailed
            return .merge(stopSpeech(), holdTimers())
        }
        let isRemote = state.talker == .remote
        state.interjection?.listening = ScreenGuideListening(isRecording: isRemote)
        if isRemote { state.remoteVoice = .listening }
        if let act = state.act, act.isWaiting, let step = act.step {
            state.interjection?.waiting = .init(step: step.id, wasArmed: act.isArmed)
        }
        return .merge(
            .concatenate(stopSpeech(), .merge(holdTimers(), listen(state.talker))),
            .send(.act(.holding(true)))
        )
    }

    /// Ends the recording for the run and lets it go on, unless the user is typing.
    func endInterjecting(_ state: inout State, _ failure: ScreenGuideVoiceFailure? = nil) -> Effect<Action> {
        state.interjection?.listening = nil
        state.interjection?.isTranscribing = false
        state.interjection?.failure = failure
        state.interjection?.waiting = nil
        return .merge(
            .cancel(id: CancelID.voice), .cancel(id: CancelID.voiceTimer),
            state.interjection?.isTyping == true ? .none : .send(.act(.holding(false)))
        )
    }

    /// The talk key and its recording while a run goes on. Nil when the action is not about that.
    func reduceInterjectedVoice(_ state: inout State, _ action: VoiceAction) -> Effect<Action>? {
        guard let listening = state.interjection?.listening else { return nil }
        switch action {
        case .released, .remoteReleased, .maximumReached:
            guard state.isEnded(by: action) else { return Effect.none }
            state.isTalkKeyDown = false
            // The key-up was lost, so what was heard may be anybody's.
            if action == .maximumReached { state.interjection?.waiting = nil }
            // A slip says nothing.
            guard state.isHeldLongEnough || state.talker == .remote else { return endInterjecting(&state) }
            guard listening.isRecording else { return endInterjecting(&state, .noSpeech) }
            state.interjection?.isTranscribing = true
            let talker = state.talker
            return .merge(
                // The last words may take longer than what is left of the waiting time.
                .send(.act(.holding(true))),
                .run { [voice] _ in await voice.finish(talker) },
                .run { [clock] send in
                    try await clock.sleep(for: Self.transcriptionTimeout)
                    await send(.voice(.failed(.recordingFailed)))
                }
                .cancellable(id: CancelID.voiceTimer, cancelInFlight: true)
            )

        case let .ready(readiness):
            guard case let .ready(locale) = readiness else { return endInterjecting(&state, .recordingFailed) }
            state.interjection?.waiting?.locale = locale.identifier
            return Effect.none

        case let .event(event):
            switch event {
            case .started:
                state.interjection?.listening?.isRecording = true
            case let .partial(text):
                state.interjection?.listening?.transcript = text
            case let .finished(text):
                guard state.interjection?.isTranscribing == true else { return Effect.none }
                let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !words.isEmpty else { return endInterjecting(&state) }
                state.interjection?.listening = nil
                state.interjection?.isTranscribing = false
                let waiting = state.interjection?.waiting
                state.interjection?.waiting = nil
                if let waiting, let locale = waiting.locale, let act = state.act, act.isWaiting, act.step?.id == waiting.step {
                    let reply = act.reply(words, in: locale)
                    Logger.screenGuide.notice("Act speech while waiting: \(reply.rawValue, privacy: .public), ready \(waiting.wasArmed, privacy: .public)")
                    if reply == .yes, waiting.wasArmed {
                        state.interjection?.isTyping = false
                        return .merge(
                            .cancel(id: CancelID.voice), .cancel(id: CancelID.voiceTimer), .send(.act(.agreed(waiting.step)))
                        )
                    }
                    // Also a yes that came too early for this step. It is shown again, so that the user can say it now.
                    if reply != .message {
                        state.interjection?.heard = .init(step: waiting.step, words: words)
                        return endInterjecting(&state)
                    }
                }
                return .merge(
                    .cancel(id: CancelID.voice), .cancel(id: CancelID.voiceTimer),
                    deliver(words, isHoldingOn: state.interjection?.isTyping == true)
                )
            }
            return Effect.none

        case let .failed(failure):
            return endInterjecting(&state, failure)

        case .remoteCancelled:
            guard state.talker == .remote else { return Effect.none }
            state.isTalkKeyDown = false
            return endInterjecting(&state)

        default:
            return nil
        }
    }
}

extension ScreenGuideActFeature.State {
    /// What words said to the step in hand stand for.
    func reply(_ words: String, in locale: String) -> ScreenGuideSpokenReply {
        var isDone = false, allowsMishearing = false
        switch stage {
        case .handingOver: isDone = true
        case let .confirming(step, warnings): allowsMishearing = !warnings.contains(where: \.isSerious) && !step.operation.mayLoseSomething
        default: break
        }
        return .judge(words, in: locale, isDone: isDone, allowsMishearing: allowsMishearing)
    }
}

private extension ScreenGuideOperation {
    /// Even without a warning: the tool in hand may be an eraser the app does not show, nobody may know what is at a place, and
    /// new text replaces the old. These take the word itself, as deleting does.
    var mayLoseSomething: Bool {
        switch self {
        case .draw, .click, .replaceText: true
        case .press, .choose, .focus, .submit, .insertText, .reveal, .page, .openApp, .quitApp: false
        }
    }
}

extension ScreenGuideFeature.State {
    var interjectionText: String { interjection?.text ?? "" }
}

public extension ScreenGuideFeature.State {
    /// Whether the panel may have the keyboard. The other app keeps it during a run or a lesson, except while the user types.
    var takesKeyboard: Bool {
        if act?.isRunning == true { return interjection?.isTyping == true }
        return teach?.isRunning != true
    }
}
