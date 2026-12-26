/// The microphone stays open, sentence after sentence, until the user ends it. Each sentence is a recording of its own.
public struct ScreenGuideOpenListening: Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        /// The microphone is closed for now.
        case idle
        case listening
        /// Waiting for the last words of a sentence.
        case finishing
    }
    /// What the session was started with.
    var target: ScreenGuideSessionTarget
    public internal(set) var stage = Stage.idle
    public internal(set) var isRecording = false
    public internal(set) var transcript = ""
    /// Skywalk would hear itself.
    public internal(set) var isSpeaking = false
    /// Only then does a recording begin, so that all of them use the same microphone.
    var isPrepared = false
    /// Something may still be kept for the next recording.
    var mayKeep = false
    /// Skywalk's voice is not heard here, so one can talk over it.
    var isDuplex = false
    /// A yes was heard, which counts only by hand.
    public internal(set) var needsHand = false
    public internal(set) var failure: ScreenGuideVoiceFailure?
    /// Counts recordings, so that a late result of an earlier one is ignored.
    var round = 0
    var locale = "en"

    init(target: ScreenGuideSessionTarget) { self.target = target }
}

extension ScreenGuideFeature.State {
    /// The only rule for when the microphone may be open. Read after every action.
    var mayListenOpenly: Bool {
        guard let open, open.failure == nil, !open.isSpeaking || open.isDuplex, !isTalkKeyDown, recordingIsTranscribing == nil,
              interjection?.isTyping != true,
              // Nobody's words may replace a draft the user is working on.
              delegate?.isTouched != true || delegate?.isWaiting != true else { return false }
        if act?.isRunning == true { return true }
        guard !isBusy, context != nil else { return false }
        return switch phase {
        case .asking: question.allSatisfy(\.isWhitespace)
        case .thinking: !isScrolling
        case .answering, .answered, .incomplete, .instant, .failed, .voiceFailed: true
        default: false
        }
    }

    /// Something on the panel waits for the user's yes.
    var hasOffer: Bool {
        plan?.stage == .proposed || act?.stage == .offered || act?.isWaiting == true || teach?.stage == .offered
            || app?.isWaiting == true || memory?.isWaiting == true || delegate?.isWaiting == true
    }

    /// The open microphone heard the current question, so nothing it leads to starts or quits by itself.
    var asksByHand: Bool { askedTarget != nil }
}
