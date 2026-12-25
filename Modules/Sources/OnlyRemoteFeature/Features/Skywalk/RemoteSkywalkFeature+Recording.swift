import ComposableArchitecture
import Foundation
import RemoteCore

extension RemoteSkywalkFeature {
    func reduceRecording(_ state: inout State, _ action: Action) -> Effect<Action> {
        switch action {
        case .pressed:
            return press(&state)

        case .released:
            guard state.phase == .listening else { return .none }
            if state.isCancelArmed { return cancelRecording(&state) }
            guard state.isHeldLongEnough else { return .merge(cancelRecording(&state), show(.tooShort, &state)) }
            return finishRecording(&state)

        case .accessibilityActivated:
            return state.phase == .listening ? finishRecording(&state) : press(&state)

        case let .slidAway(isAway):
            guard state.phase == .listening else { return .none }
            state.isCancelArmed = isAway
            return .none

        case .cancelled:
            return cancelRecording(&state)

        case let .heldLongEnough(id):
            if id == state.utteranceID { state.isHeldLongEnough = true }
            return .none

        case let .maximumReached(id):
            guard id == state.utteranceID, state.phase == .listening else { return .none }
            return finishRecording(&state)

        case let .recordingStarted(id):
            if id == state.utteranceID, state.phase == .listening { state.isRecording = true }
            return .none

        case let .failed(id, notice):
            guard id == state.utteranceID else { return .none }
            return .merge(reset(&state), show(notice, &state))

        case let .statusReceived(status):
            guard status.utteranceID == state.utteranceID else { return .none }
            switch status.state {
            case .listening:
                return .none
            case .transcribing:
                // The Mac has reached its own limit.
                guard state.phase == .listening, let id = state.utteranceID else { return .none }
                state.phase = .transcribing
                state.isRecording = false
                state.isCancelArmed = false
                return .merge(.cancel(id: CancelID.utterance), .cancel(id: CancelID.hold), awaitResponse(id))
            case .finished:
                return reset(&state)
            case let .failed(failure):
                return .merge(reset(&state), show(RemoteSkywalkNotice(failure), &state))
            }

        case let .responseTimedOut(id):
            guard id == state.utteranceID else { return .none }
            return .merge(reset(&state), show(.failed, &state))

        case .connectionLost:
            guard state.phase != .idle else { return .none }
            return .merge(reset(&state), show(.offline, &state))

        case .leftForeground:
            if state.phase == .listening { return cancelRecording(&state) }
            // The last words may still be on their way; only the answer is no longer waited for.
            forget(&state)
            return .cancel(id: CancelID.response)

        default:
            return .none
        }
    }

    private func press(_ state: inout State) -> Effect<Action> {
        guard state.isButtonShown, state.phase != .listening else { return .none }
        switch state.access {
        // A subscriber must not see a paywall because StoreKit has not answered yet.
        case .unresolved: return show(.checkingPlus, &state)
        case .free: return .send(.delegate(.plusRequired))
        case .plus: break
        }
        switch microphone.permission() {
        case .denied:
            state.alert = .microphoneDenied
            return .none
        // Restored to a new device. The prompt ends the touch, so this press does not record.
        case .undetermined: return requestPermission()
        case .granted: break
        }
        let id = uuid()
        forget(&state)
        state.phase = .listening
        state.utteranceID = id
        state.notice = nil
        return .merge(
            .cancel(id: CancelID.notice), .cancel(id: CancelID.response), .cancel(id: CancelID.tail),
            stream(id), hold(id)
        )
    }

    /// The only sender of an utterance. One message is on its way at a time, so the audio stays in order.
    private func stream(_ id: UUID) -> Effect<Action> {
        .run { [connection, microphone] send in
            // Before `begin`, which can take a while on a slow network: nothing said is lost, and a release that comes
            // meanwhile finds a recording to end. Leaving this scope ends the stream and with it the microphone.
            let audio = microphone.record()
            do {
                try await connection.sendSkywalkVoice(.init(utteranceID: id, content: .begin))
                var hasStarted = false
                for try await chunk in audio {
                    if !hasStarted {
                        hasStarted = true
                        await send(.recordingStarted(id))
                    }
                    try await connection.sendSkywalkVoice(.init(utteranceID: id, content: .audio(chunk)))
                }
                try Task.checkCancellation()
                try await connection.sendSkywalkVoice(.init(utteranceID: id, content: .end))
            } catch is CancellationError {
                // A closed session throws this too, and then nobody else ends the recording.
                if !Task.isCancelled { await send(.failed(id, .offline)) }
            } catch let error as RemoteProtocolError {
                await send(.failed(id, RemoteSkywalkNotice(error)))
            } catch {
                // The microphone, not the connection.
                try? await connection.sendSkywalkVoice(.init(utteranceID: id, content: .cancel))
                await send(.failed(id, .failed))
            }
        }
        .cancellable(id: CancelID.utterance, cancelInFlight: true)
    }

    private func hold(_ id: UUID) -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: Self.minimumHold)
            await send(.heldLongEnough(id))
            try await clock.sleep(for: .seconds(RemoteSkywalkVoiceLimits.maximumSeconds) - Self.minimumHold)
            await send(.maximumReached(id))
        }
        .cancellable(id: CancelID.hold, cancelInFlight: true)
    }

    private func finishRecording(_ state: inout State) -> Effect<Action> {
        guard let id = state.utteranceID else { return .none }
        state.phase = .transcribing
        state.isRecording = false
        state.isCancelArmed = false
        return .merge(
            .cancel(id: CancelID.hold),
            .run { [clock, microphone] _ in
                try await clock.sleep(for: Self.tail)
                await microphone.finish()
            }
            .cancellable(id: CancelID.tail, cancelInFlight: true),
            awaitResponse(id)
        )
    }

    private func awaitResponse(_ id: UUID) -> Effect<Action> {
        .run { [clock] send in
            try await clock.sleep(for: Self.responseTimeout)
            await send(.responseTimedOut(id))
        }
        .cancellable(id: CancelID.response, cancelInFlight: true)
    }

    /// Stops the microphone and tells the Mac to forget what it heard. Only while recording.
    func cancelRecording(_ state: inout State) -> Effect<Action> {
        guard state.phase == .listening, let id = state.utteranceID else { return .none }
        forget(&state)
        return .concatenate(
            .merge(.cancel(id: CancelID.utterance), .cancel(id: CancelID.hold)),
            .run { [connection] _ in try? await connection.sendSkywalkVoice(.init(utteranceID: id, content: .cancel)) }
        )
    }

    private func reset(_ state: inout State) -> Effect<Action> {
        forget(&state)
        return .merge([CancelID.utterance, .hold, .tail, .response].map { .cancel(id: $0) })
    }

    private func forget(_ state: inout State) {
        state.phase = .idle
        state.utteranceID = nil
        state.isRecording = false
        state.isHeldLongEnough = false
        state.isCancelArmed = false
    }

    private func show(_ notice: RemoteSkywalkNotice, _ state: inout State) -> Effect<Action> {
        state.notice = notice
        return .run { [clock] send in
            try await clock.sleep(for: Self.noticeDuration)
            await send(.noticeExpired)
        }
        .cancellable(id: CancelID.notice, cancelInFlight: true)
    }
}
