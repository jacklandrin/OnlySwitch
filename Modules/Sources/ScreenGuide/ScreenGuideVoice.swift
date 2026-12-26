import ComposableArchitecture
import Foundation

public enum ScreenGuideMicrophoneAccess: Equatable, Sendable { case undetermined, denied, allowed }

public enum ScreenGuideSpeechEngine: Equatable, Sendable { case speech, dictation }

public struct ScreenGuideSpeechLocale: Equatable, Sendable {
    public var identifier: String
    public var engine: ScreenGuideSpeechEngine

    public init(identifier: String, engine: ScreenGuideSpeechEngine) {
        self.identifier = identifier; self.engine = engine
    }
}

public enum ScreenGuideVoiceReadiness: Equatable, Sendable {
    case ready(ScreenGuideSpeechLocale)
    case needsDownload(ScreenGuideSpeechLocale)
    case unsupported
}

public enum ScreenGuideVoiceEvent: Equatable, Sendable {
    /// Audio is arriving; anything said before this is lost.
    case started
    case partial(String)
    case finished(String)
}

public enum ScreenGuideVoiceFailure: Error, Equatable, Sendable, CaseIterable {
    case noSpeech, noInput, microphoneMuted, deviceChanged, recordingFailed, downloadFailed
}

public struct ScreenGuideListening: Equatable, Sendable {
    public var isRecording = false
    public var transcript = ""
}

@DependencyClient
public struct ScreenGuideVoiceClient: Sendable {
    public var microphone: @Sendable () -> ScreenGuideMicrophoneAccess = { .denied }
    /// Shows the system prompt. Call only from an explicit user action.
    public var requestMicrophone: @Sendable () async -> Void
    public var openMicrophoneSettings: @Sendable () async -> Void
    /// BCP 47 identifiers that can be recognized on this Mac.
    public var supportedLocales: @Sendable () async -> [String] = { [] }
    /// Never downloads. `choice` is nil to follow the app language.
    public var readiness: @Sendable (_ choice: String?) async -> ScreenGuideVoiceReadiness = { _ in .unsupported }
    /// Progress from 0 to 1. Call only from an explicit user action.
    public var download: @Sendable (ScreenGuideSpeechLocale) -> AsyncThrowingStream<Double, any Error> = { _ in .finished() }
    /// Records until `finish`, then emits `.finished`. Ending the stream early discards everything.
    public var listen: @Sendable (ScreenGuideSpeechLocale, ScreenGuideVoiceSource) -> AsyncThrowingStream<ScreenGuideVoiceEvent, any Error> = {
        _, _ in .finished()
    }
    public var finish: @Sendable (ScreenGuideVoiceSource) async -> Void
    /// Keeps the open microphone and Skywalk's voice together as long as it is read, for the recordings of `.open`. Tells first
    /// when they are ready, then on every change, whether the user can talk over Skywalk without its own voice being heard.
    public var duplex: @Sendable () -> AsyncStream<Bool> = { .finished }
    /// Listening is paused: nothing that is said from now on may be part of a later recording of `.open`.
    public var pauseOpen: @Sendable () async -> Void
}

@DependencyClient
public struct ScreenGuideSpeakerClient: Sendable {
    /// VoiceOver already reads the answer.
    public var isVoiceOverOn: @Sendable () -> Bool = { false }
    /// Returns when the text has been spoken. Cancelling stops the speech.
    public var speak: @Sendable (String) async -> Void
    /// Reads sentences in order as they arrive, all in one voice. The question helps to tell the language of a short
    /// first sentence. Returns when the stream has ended and all was spoken. Cancelling stops at once and drops the rest.
    public var read: @Sendable (_ question: String, _ sentences: AsyncStream<String>) async -> Void
    /// Whether the speech can be heard: now, and whenever that changes. A new stream per call.
    public var activity: @Sendable () async -> AsyncStream<Bool> = { .finished }
}

@DependencyClient
public struct ScreenGuideSwitchClient: Sendable {
    /// Allowed switches that this Mac has.
    public var offered: @Sendable () async -> [ScreenGuideSwitch] = { [] }
    /// Every allowed switch, also those this Mac does not have. Creates none.
    public var known: @Sendable () async -> [ScreenGuideSwitch] = { [] }
    public var perform: @Sendable (ScreenGuideAction) async -> ScreenGuideActionOutcome = { _ in .failed }
}

extension ScreenGuideVoiceClient: TestDependencyKey { public static let testValue = Self() }
extension ScreenGuideSpeakerClient: TestDependencyKey { public static let testValue = Self() }
extension ScreenGuideSwitchClient: TestDependencyKey { public static let testValue = Self() }

public extension DependencyValues {
    var screenGuideVoice: ScreenGuideVoiceClient {
        get { self[ScreenGuideVoiceClient.self] }
        set { self[ScreenGuideVoiceClient.self] = newValue }
    }
    var screenGuideSpeaker: ScreenGuideSpeakerClient {
        get { self[ScreenGuideSpeakerClient.self] }
        set { self[ScreenGuideSpeakerClient.self] = newValue }
    }
    var screenGuideSwitches: ScreenGuideSwitchClient {
        get { self[ScreenGuideSwitchClient.self] }
        set { self[ScreenGuideSwitchClient.self] = newValue }
    }
}
