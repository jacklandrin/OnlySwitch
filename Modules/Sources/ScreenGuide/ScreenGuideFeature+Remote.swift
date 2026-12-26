import ComposableArchitecture

public enum ScreenGuideVoiceSource: Equatable, Sendable {
    case mac, remote
    /// The Mac's, while it stays open from sentence to sentence.
    case open
}

/// How the phone's latest press is going. Stays after it has ended, until the next one.
public enum ScreenGuideRemoteVoice: Equatable, Sendable {
    case listening, transcribing
    case finished
    case cancelled
    case busy
    /// The panel shows what is missing.
    case notReady
    /// Sleep, the lock screen or a switch to another user.
    case interrupted
    case failed(ScreenGuideVoiceFailure)

    public var isActive: Bool { self == .listening || self == .transcribing }
}

extension ScreenGuideFeature.State {
    /// Whether something is being recorded or transcribed; true is the second.
    var recordingIsTranscribing: Bool? {
        if let interjection, interjection.listening != nil { return interjection.isTranscribing }
        switch phase {
        case .listening: return false
        case .transcribing: return true
        default: return nil
        }
    }

    /// The Mac's key and the phone never end each other's recording.
    func isTaken(from source: ScreenGuideVoiceSource) -> Bool {
        talker != source && (isTalkKeyDown || recordingIsTranscribing != nil)
    }

    /// A press that does nothing: a repeat, or one that would cut off switches being changed, a lesson, the other
    /// microphone or the last words said to a run.
    func refuses(_ source: ScreenGuideVoiceSource) -> Bool {
        let isRunning = act?.isRunning == true
        return isTalkKeyDown || isTaken(from: source) || (isRunning ? interjection?.isTranscribing == true : isBusy)
    }

    /// Lets the phone's side ask before it touches anything.
    public var refusesRemote: Bool { refuses(.remote) }

    /// A release counts only for whoever pressed.
    func isEnded(by action: ScreenGuideFeature.VoiceAction) -> Bool {
        guard isTalkKeyDown else { return false }
        return switch action {
        case .released: talker == .mac
        case .remoteReleased: talker == .remote
        default: true
        }
    }
}

extension ScreenGuideFeature {
    /// Runs after every action, because a recording can end in many ways: closing the panel, stopping the run, the lock screen.
    func followRemoteVoice(_ state: inout State, _ action: Action) {
        guard state.remoteVoice?.isActive == true else { return }
        if let isTranscribing = state.recordingIsTranscribing {
            state.remoteVoice = isTranscribing ? .transcribing : .listening
            return
        }
        state.isTalkKeyDown = false
        state.remoteVoice = switch action {
        case .voice(.pressed), .voice(.ready): .notReady
        case let .voice(.failed(failure)): .failed(failure)
        case let .voice(.event(.finished(text))): text.allSatisfy(\.isWhitespace) ? .failed(.noSpeech) : .finished
        case .voice(.interrupted): .interrupted
        default: .cancelled
        }
    }
}
