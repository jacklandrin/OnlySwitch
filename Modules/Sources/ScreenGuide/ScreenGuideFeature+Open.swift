import ComposableArchitecture
import Foundation

/// The microphone that stays open. It asks, changes a run and stops, but never confirms: anyone in the room may be heard.
extension ScreenGuideFeature {
    static let sentencePause: Duration = .milliseconds(1200)
    /// After nothing but "stop".
    static let stopPause: Duration = .milliseconds(500)
    static let sentenceLimit: Duration = .seconds(55)
    static let openIdleLimit: Duration = .seconds(120)
    static let preparationLimit: Duration = .seconds(3)

    @CasePathable
    public enum OpenAction: Equatable, Sendable {
        case endTapped
        case speaking(Bool)
        /// Whether one can talk over Skywalk.
        case duplex(Bool)
        case preparingTookTooLong
        /// The model, a host or a setting may have changed. What follows every action looks at them.
        case settingsChanged
        /// These carry the number of their recording.
        case ready(Int, ScreenGuideVoiceReadiness)
        case event(Int, ScreenGuideVoiceEvent)
        case paused(Int)
        case heard(Int, String, ScreenGuideContext?)
        case failed(Int, ScreenGuideVoiceFailure)
        case quiet
    }

    private enum OpenID: CaseIterable { case voice, pause, limit, quiet, speech, changes, duplex, preparing }

    /// Asked before the release is handled, which forgets the press. VoiceOver would be heard, so there is no open microphone with it.
    func isTap(_ state: State, _ action: VoiceAction) -> Bool {
        action == .released && state.isTalkKeyDown && state.talker == .mac && !state.isHeldLongEnough
            && preferences.allowsOpenListening() && voice.microphone() == .allowed && !speaker.isVoiceOverOn()
    }

    func toggleOpen(_ state: inout State) {
        guard state.open == nil else { state.open = nil; return }
        guard let choice = model.selected(), let destination = model.destinationOf(choice) else { return }
        state.open = ScreenGuideOpenListening(target: .init(choice: choice, destinationID: destination.id))
        // Not over a question about consent or a permission. Over text in the field it begins paused, as when typing.
        guard state.mayListenOpenly || state.phase == .asking else { state.open = nil; return }
        if !ScreenGuideSessionTarget.supports(choice.provider) {
            state.openNotice = .modelUnsupported
        } else if !actModelIsSupported() {
            state.openNotice = .actModelUnsupported
        } else {
            return
        }
        state.open = nil
    }

    /// No other model is ever chosen in the place of one that is not supported.
    private func actModelIsSupported() -> Bool {
        guard preferences.allowsAct(), let choice = preferences.actModel() else { return true }
        return ScreenGuideSessionTarget.supports(choice.provider)
    }

    /// A session ends at once, whatever its stage, when what it was started under no longer holds.
    private func endOutdated(_ state: inout State) {
        guard let open = state.open else { return }
        if !preferences.allowsOpenListening() || speaker.isVoiceOverOn() {
            state.open = nil
        } else if !open.target.isCurrent(model, preferences) || !actModelIsSupported() {
            state.open = nil
            state.openNotice = .modelChanged
        }
    }

    /// Runs after every action, because listening can become possible or impossible in many ways.
    func followOpen(_ state: inout State) -> Effect<Action> {
        endOutdated(&state)
        guard let open = state.open else {
            guard state.isOpenLive else { return .none }
            state.isOpenLive = false
            return .merge(OpenID.allCases.map { .cancel(id: $0) } + [letRunGoOn(state)])
        }
        // Nor does an offered run start on it. `letRunGoOn` lets it, once the sentence has turned out to change nothing.
        if state.act?.startsUnasked == true, open.stage != .idle, !open.transcript.allSatisfy(\.isWhitespace),
           ScreenGuideSpokenReply.judge(open.transcript, in: open.locale, isDone: false, allowsMishearing: false) != .unclear {
            state.act?.isTalkedOver = true
        }
        var effects: [Effect<Action>] = []
        if !state.isOpenLive {
            state.isOpenLive = true
            effects += [prepare(), watchSpeech(), watchChanges(), waitForQuiet()]
        }
        switch (state.mayListenOpenly && open.isPrepared, open.stage) {
        case (true, .idle):
            state.open?.mayKeep = true
            state.open?.stage = .listening
            state.open?.isRecording = false
            state.open?.transcript = ""
            state.open?.round += 1
            effects.append(listenOpenly(open.round + 1))
        case (false, .listening), (false, .finishing):
            state.open?.stage = .idle
            state.open?.isRecording = false
            state.open?.transcript = ""
            effects += [OpenID.voice, .pause, .limit].map { .cancel(id: $0) }
            effects.append(letRunGoOn(state))
        default: break
        }
        if !state.mayListenOpenly, state.open?.mayKeep == true {
            state.open?.mayKeep = false
            effects.append(.run { [voice] _ in await voice.pauseOpen() })
        }
        return .merge(effects)
    }

    func reduceOpen(_ state: inout State, _ action: OpenAction) -> Effect<Action> {
        // First, so that nothing heard is used once the session no longer holds, even if nobody has told it yet.
        endOutdated(&state)
        guard let open = state.open else { return .none }
        switch action {
        case .endTapped:
            state.open = nil
            return .none

        case let .speaking(isSpeaking):
            state.open?.isSpeaking = isSpeaking
            return .none

        case let .duplex(isDuplex):
            state.open?.isPrepared = true
            state.open?.isDuplex = isDuplex
            return .cancel(id: OpenID.preparing)

        case .preparingTookTooLong:
            guard !open.isPrepared else { return .none }
            state.open?.isPrepared = true
            // It must not begin later, beside a recording that does not use it.
            return .cancel(id: OpenID.duplex)

        case .settingsChanged:
            return .none

        case let .ready(round, readiness):
            guard round == open.round, open.stage == .listening else { return .none }
            switch readiness {
            case let .ready(locale):
                state.open?.locale = locale.identifier
            // The run stays on screen; the next press outside it offers the download.
            case .needsDownload where state.act?.isRunning == true, .unsupported where state.act?.isRunning == true:
                state.open?.failure = .recordingFailed
            case let .needsDownload(locale):
                state.open = nil
                state.phase = .needsSpeechDownload(locale)
                return dropReply()
            case .unsupported:
                state.open = nil
                state.phase = .speechUnsupported
                return dropReply()
            }
            return .none

        case let .event(round, event):
            guard round == open.round, open.stage != .idle else { return .none }
            switch event {
            case .started:
                state.open?.isRecording = true
                return .none
            case let .partial(text):
                guard text != open.transcript else { return .none }
                state.open?.transcript = text
                state.open?.needsHand = false
                guard open.stage == .listening, !text.allSatisfy(\.isWhitespace) else { return .none }
                let pause = ScreenGuideInstantCommand.isStop(text) ? Self.stopPause : Self.sentencePause
                let reply = ScreenGuideSpokenReply.judge(text, in: open.locale, isDone: false, allowsMishearing: false)
                let isNoise = reply == .unclear
                return .merge(
                    // Skywalk falls silent as soon as the user talks over it. A "yes" or "hm" only shows that they listen.
                    open.isSpeaking && (reply == .message || ScreenGuideInstantCommand.isStop(text)) ? stopSpeech() : .none,
                    end(round, after: pause, id: .pause),
                    open.transcript.allSatisfy(\.isWhitespace) ? end(round, after: Self.sentenceLimit, id: .limit) : .none,
                    // No step starts on what the user may be about to take back.
                    state.act?.isRunning == true && !isNoise ? .send(.act(.holding(true))) : .none
                )
            // Comes as `heard`.
            case .finished: return .none
            }

        case let .paused(round):
            guard round == open.round, open.stage == .listening else { return .none }
            state.open?.stage = .finishing
            return .merge(
                .cancel(id: OpenID.limit),
                .run { [voice] _ in await voice.finish(.open) },
                .run { [clock] send in
                    try await clock.sleep(for: Self.transcriptionTimeout)
                    await send(.open(.failed(round, .recordingFailed)))
                }
                .cancellable(id: OpenID.pause, cancelInFlight: true)
            )

        case let .heard(round, text, front):
            guard round == open.round, open.stage != .idle else { return .none }
            state.open?.stage = .idle
            state.open?.transcript = ""
            return .merge(
                .cancel(id: OpenID.pause), .cancel(id: OpenID.limit), waitForQuiet(),
                use(&state, text.trimmingCharacters(in: .whitespacesAndNewlines), front, open)
            )

        case let .failed(round, failure):
            guard round == open.round, open.stage != .idle else { return .none }
            state.open?.stage = .idle
            state.open?.transcript = ""
            // The next recording takes the microphone that is there now. It also replaces this one.
            var recording = Effect<Action>.none
            if failure != .deviceChanged {
                state.open?.failure = failure
                // Still open when the last words never arrived.
                recording = .cancel(id: OpenID.voice)
            }
            return .merge(recording, .cancel(id: OpenID.pause), .cancel(id: OpenID.limit), letRunGoOn(state))

        case .quiet:
            // Also while the talk key or the phone is recording.
            let isInUse = state.isBusy || state.phase.isWaitingForReply || open.isSpeaking || state.isTalkKeyDown
                || state.recordingIsTranscribing != nil || !open.transcript.allSatisfy(\.isWhitespace)
            if isInUse { return waitForQuiet() }
            state.open = nil
            return .none
        }
    }

    /// The panel no longer shows the question under way, so nothing of it is sent or read aloud.
    private func dropReply() -> Effect<Action> { .merge(.cancel(id: CancelID.ask), stopSpeech()) }

    private func use(
        _ state: inout State, _ words: String, _ front: ScreenGuideContext?, _ open: ScreenGuideOpenListening
    ) -> Effect<Action> {
        if let act = state.act, act.isRunning {
            guard !words.isEmpty else { return letRunGoOn(state) }
            if ScreenGuideInstantCommand.isStop(words) { return .send(.act(.heard(words))) }
            let reply = act.reply(words, in: open.locale)
            guard reply == .message else {
                state.open?.needsHand = reply == .yes && act.isWaiting
                return letRunGoOn(state)
            }
            // Anyone may have said it, so it makes no app quit without a yes.
            state.act?.quitsByHand = true
            return deliver(words, isHoldingOn: state.interjection?.isTyping == true)
        }
        guard !words.isEmpty else { return letRunGoOn(state) }
        if ScreenGuideInstantCommand.isStop(words) {
            // An offered run then waits for a click.
            state.act?.mayStartItself = false
            switch state.phase {
            case .answering: return .send(.stopAnswerTapped)
            case .thinking:
                state.phase = .asking
                state.question = ""
                return .merge(.cancel(id: CancelID.ask), .cancel(id: CancelID.speech))
            default: return .merge(stopSpeech(), letRunGoOn(state))
            }
        }
        let reply = ScreenGuideSpokenReply.judge(words, in: open.locale, isDone: false, allowsMishearing: true)
        guard reply == .message else {
            let needsHand = reply == .yes && state.hasOffer
            state.open?.needsHand = needsHand
            return letRunGoOn(state)
        }
        if let front {
            state.context = front
            state.captureScope = front.windowID == nil ? .display : preferences.scope()
        }
        state.question = words
        let asking = submit(&state, askedTarget: open.target)
        return .concatenate(.merge(stopSpeech(), .cancel(id: CancelID.highlight), .cancel(id: CancelID.plan)), asking)
    }

    /// Unless the user is typing to it or holds the key.
    private func letRunGoOn(_ state: State) -> Effect<Action> {
        if state.act?.startsUnasked == true, state.act?.isTalkedOver == true, !state.isTalkKeyDown { return .send(.act(.appeared)) }
        guard state.act?.isRunning == true, state.act?.isHolding == true, state.interjection?.isTyping != true,
              state.interjection?.listening == nil else { return .none }
        return .send(.act(.holding(false)))
    }

    private func listenOpenly(_ round: Int) -> Effect<Action> {
        .run { [voice, preferences, screen] send in
            let readiness = await voice.readiness(preferences.speechLocale())
            await send(.open(.ready(round, readiness)))
            guard case let .ready(locale) = readiness, !Task.isCancelled else { return }
            do {
                for try await event in voice.listen(locale, .open) {
                    if case let .finished(text) = event {
                        await send(.open(.heard(round, text, await screen.frontContext())))
                    } else {
                        await send(.open(.event(round, event)))
                    }
                }
            } catch is CancellationError {
            } catch {
                await send(.open(.failed(round, error as? ScreenGuideVoiceFailure ?? .recordingFailed)))
            }
        }
        .cancellable(id: OpenID.voice, cancelInFlight: true)
    }

    private func end(_ round: Int, after time: Duration, id: OpenID) -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: time)
            await send(.open(.paused(round)))
        }
        .cancellable(id: id, cancelInFlight: true)
    }

    private func waitForQuiet() -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: Self.openIdleLimit)
            await send(.open(.quiet))
        }
        .cancellable(id: OpenID.quiet, cancelInFlight: true)
    }

    private func watchSpeech() -> Effect<Action> {
        .run { [speaker] send in
            for await isSpeaking in await speaker.activity() { await send(.open(.speaking(isSpeaking))) }
        }
        .cancellable(id: OpenID.speech, cancelInFlight: true)
    }

    private func prepare() -> Effect<Action> {
        let limit = Effect<Action>.run { [clock] send in
            try await clock.sleep(for: Self.preparationLimit)
            await send(.open(.preparingTookTooLong))
        }
        .cancellable(id: OpenID.preparing, cancelInFlight: true)
        return .merge(limit, .run { [voice] send in
            for await isDuplex in voice.duplex() { await send(.open(.duplex(isDuplex))) }
            // Without it, the microphone pauses while Skywalk speaks.
            await send(.open(.duplex(false)))
        }
        .cancellable(id: OpenID.duplex, cancelInFlight: true))
    }

    /// So that a session ends also while nothing is said.
    private func watchChanges() -> Effect<Action> {
        .run { [model] send in
            for await _ in model.changes() { await send(.open(.settingsChanged)) }
        }
        .cancellable(id: OpenID.changes, cancelInFlight: true)
    }
}
