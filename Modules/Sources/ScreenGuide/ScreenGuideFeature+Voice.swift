import ComposableArchitecture
import Foundation

extension ScreenGuideFeature {
    /// A shorter press is a slip, not a question.
    static let minimumHold: Duration = .milliseconds(300)
    /// macOS can lose the key-up, for example while a menu is open.
    static let maximumHold: Duration = .seconds(60)
    static let transcriptionTimeout: Duration = .seconds(10)

    @CasePathable
    public enum VoiceAction: Equatable, Sendable {
        case pressed(ScreenGuideContext)
        case released
        case heldLongEnough
        case maximumReached
        case ready(ScreenGuideVoiceReadiness)
        case event(ScreenGuideVoiceEvent)
        case failed(ScreenGuideVoiceFailure)
        /// Sleep, the lock screen or a switch to another user.
        case interrupted
        case allowMicrophoneTapped
        case openMicrophoneSettingsTapped
        case downloadTapped
        case downloadProgressed(Double)
    }

    func reduceVoice(_ state: inout State, _ action: VoiceAction) -> Effect<Action> {
        if let effect = reduceInterjectedVoice(&state, action) { return effect }
        switch action {
        case let .pressed(context):
            if state.act?.isRunning == true { return interject(&state) }
            // Repeats, and a press that would cut off switches being changed or a lesson.
            guard !state.isTalkKeyDown, !state.isBusy else { return .none }
            beginTalking(&state, context)
            state.isTalkKeyDown = true
            guard state.phase == .asking else { return .concatenate(stopEverything(), holdTimers()) }
            let access = voice.microphone()
            guard access == .allowed else {
                state.phase = .needsMicrophone(access)
                return .concatenate(stopEverything(), holdTimers())
            }
            state.phase = .listening(ScreenGuideListening())
            return .concatenate(stopEverything(), .merge(holdTimers(), listen()))

        case .heldLongEnough:
            state.isHeldLongEnough = true
            return .none

        case .released, .maximumReached:
            guard state.isTalkKeyDown else { return .none }
            state.isTalkKeyDown = false
            guard case let .listening(listening) = state.phase else { return .cancel(id: CancelID.voiceTimer) }
            guard state.isHeldLongEnough else {
                let kept = state.kept
                state.kept = nil
                state.phase = kept ?? .asking
                return .merge(
                    .cancel(id: CancelID.voiceTimer), .cancel(id: CancelID.voice), kept == nil ? .none : armOffers(state)
                )
            }
            guard listening.isRecording else { return fail(&state, .noSpeech) }
            state.phase = .transcribing(listening.transcript)
            return .merge(
                .run { [voice] _ in await voice.finish() },
                .run { [clock] send in
                    try await clock.sleep(for: Self.transcriptionTimeout)
                    await send(.voice(.failed(.recordingFailed)))
                }
                .cancellable(id: CancelID.voiceTimer, cancelInFlight: true)
            )

        case let .ready(readiness):
            guard case .listening = state.phase else { return .none }
            switch readiness {
            case .ready: return .none
            case let .needsDownload(locale): state.phase = .needsSpeechDownload(locale)
            case .unsupported: state.phase = .speechUnsupported
            }
            return .cancel(id: CancelID.voice)

        case let .event(event):
            return reduceEvent(&state, event)

        case let .failed(failure):
            switch state.phase {
            case .listening, .transcribing, .downloadingSpeech: return fail(&state, failure)
            default: return .none
            }

        case .interrupted:
            switch state.phase {
            case .listening, .transcribing:
                clear(&state)
                return stopEverything()
            default:
                state.isTalkKeyDown = false
                // What was being said or typed to a run is dropped with it.
                let wasInterjecting = state.interjection?.listening != nil
                state.interjection = nil
                // Nothing may move for whoever comes back.
                state.act?.mayStartItself = false
                // Someone else may be there when the Mac is unlocked. What is on screen stays until the panel is closed.
                state.turns = []
                state.lastRun = nil
                state.act?.isForgotten = true
                // Nothing may move for whoever comes back, and the model is not asked instead.
                if state.phase == .thinking, state.isScrolling {
                    state.phase = readiness()
                    return .merge(stopSpeech(), .cancel(id: CancelID.voiceTimer), .cancel(id: CancelID.ask))
                }
                state.forgetsReply = state.phase.isWaitingForReply
                // An answer that is still arriving is shown, but its speech has ended for good.
                return .merge(
                    stopSpeech(), .cancel(id: CancelID.voiceTimer),
                    wasInterjecting ? .cancel(id: CancelID.voice) : .none,
                    state.act?.isRunning == true ? .send(.act(.stopTapped)) : .none,
                    state.teach?.isRunning == true ? .send(.teach(.stopTapped)) : .none,
                    state.app == nil ? .none : .send(.app(.interrupted))
                )
            }

        case .allowMicrophoneTapped:
            return .run { [voice] send in
                await voice.requestMicrophone()
                await send(.retryTapped)
            }

        case .openMicrophoneSettingsTapped:
            return .run { [voice] _ in await voice.openMicrophoneSettings() }

        case .downloadTapped:
            guard case let .needsSpeechDownload(locale) = state.phase else { return .none }
            state.phase = .downloadingSpeech(0)
            return .run { [voice] send in
                do {
                    for try await progress in voice.download(locale) { await send(.voice(.downloadProgressed(progress))) }
                    await send(.retryTapped)
                } catch is CancellationError {
                } catch {
                    await send(.voice(.failed(.downloadFailed)))
                }
            }
            .cancellable(id: CancelID.voice, cancelInFlight: true)

        case let .downloadProgressed(progress):
            guard case .downloadingSpeech = state.phase else { return .none }
            state.phase = .downloadingSpeech(progress)
            return .none
        }
    }

    /// Speech and a reply that is still arriving end at once. The conversation stays, and so does the last answer, in
    /// case the press was a slip.
    private func beginTalking(_ state: inout State, _ context: ScreenGuideContext) {
        guard state.context != nil else { return begin(&state, context) }
        state.kept = switch state.phase {
        case .answered, .incomplete, .instant: state.phase
        case let .answering(text): .incomplete(text, nil)
        default: nil
        }
        state.highlight = nil
        state.plan?.isArmed = false
        state.act?.isArmed = false
        state.act?.isTalkedOver = true
        state.teach?.isArmed = false
        state.app?.isArmed = false
        state.isHeldLongEnough = false
        // Zero stands for OnlySwitch itself, which is never asked about.
        if context.pid > 0 {
            state.context = context
            state.captureScope = context.windowID == nil ? .display : preferences.scope()
        }
        state.phase = readiness()
    }

    private func armOffers(_ state: State) -> Effect<Action> {
        .merge(
            state.plan?.stage == .proposed ? armPlan() : .none,
            state.act?.stage == .offered ? .send(.act(.appeared)) : .none,
            state.teach?.stage == .offered ? .send(.teach(.appeared)) : .none,
            state.app?.isWaiting == true ? .send(.app(.appeared)) : .none
        )
    }

    private func reduceEvent(_ state: inout State, _ event: ScreenGuideVoiceEvent) -> Effect<Action> {
        switch (event, state.phase) {
        case (.started, .listening(var listening)):
            listening.isRecording = true
            state.phase = .listening(listening)
            return .none
        case let (.partial(text), .listening(listening)):
            state.phase = .listening(ScreenGuideListening(isRecording: listening.isRecording, transcript: text))
            return .none
        case let (.partial(text), .transcribing):
            state.phase = .transcribing(text)
            return .none
        case let (.finished(text), .transcribing):
            let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty else { return fail(&state, .noSpeech) }
            state.question = question
            return .merge(.cancel(id: CancelID.voice), .cancel(id: CancelID.voiceTimer), submit(&state))
        default:
            // Late results of a cancelled recording.
            return .none
        }
    }

    private func fail(_ state: inout State, _ failure: ScreenGuideVoiceFailure) -> Effect<Action> {
        state.phase = .voiceFailed(failure)
        return .merge(.cancel(id: CancelID.voice), .cancel(id: CancelID.voiceTimer))
    }

    func holdTimers() -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: Self.minimumHold)
            await send(.voice(.heldLongEnough))
            try await clock.sleep(for: Self.maximumHold - Self.minimumHold)
            await send(.voice(.maximumReached))
        }
        .cancellable(id: CancelID.voiceTimer, cancelInFlight: true)
    }

    func listen() -> Effect<Action> {
        .run { [voice, preferences] send in
            let readiness = await voice.readiness(preferences.speechLocale())
            await send(.voice(.ready(readiness)))
            guard case let .ready(locale) = readiness, !Task.isCancelled else { return }
            do {
                for try await event in voice.listen(locale) { await send(.voice(.event(event))) }
            } catch is CancellationError {
            } catch {
                await send(.voice(.failed(error as? ScreenGuideVoiceFailure ?? .recordingFailed)))
            }
        }
        .cancellable(id: CancelID.voice, cancelInFlight: true)
    }
}
