import AppKit
import AVFAudio
import NaturalLanguage
import ScreenGuide

extension ScreenGuideSpeakerClient {
    static let app = Self(
        isVoiceOverOn: { NSWorkspace.shared.isVoiceOverEnabled },
        speak: { await ScreenGuideSpeaker.shared.speak($0) },
        read: { await ScreenGuideSpeaker.shared.read($1, question: $0) },
        activity: { await ScreenGuideSpeaker.shared.activity.stream() }
    )
}

@MainActor
final class ScreenGuideSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = ScreenGuideSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private var reading: UUID?
    /// Plays through the open microphone's own loudspeaker, which takes the voice out of what is heard.
    private var playing: Task<Void, Never>?
    let activity = ScreenGuideSpeechActivity()
    /// `utterance` is nil while it is played through the open microphone's loudspeaker.
    private var current: (id: UUID, utterance: ObjectIdentifier?, continuation: CheckedContinuation<Void, Never>)? {
        didSet {
            activity.set(current != nil)
            if current == nil { ScreenGuideSpokenWords.shared.end() }
        }
    }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Returns when the text has been spoken, or at once when the task is cancelled.
    func speak(_ text: String) async {
        reading = nil
        await say(text, voice: Self.voice(for: text))
    }

    /// Only the newest reading goes on. The voice is chosen once, so an answer never changes its voice midway.
    func read(_ sentences: AsyncStream<String>, question: String) async {
        let id = UUID()
        reading = id
        var voice: AVSpeechSynthesisVoice?
        var isFirst = true
        for await sentence in sentences {
            guard !Task.isCancelled, reading == id else { return }
            if isFirst { voice = Self.voice(for: question + "\n" + sentence) }
            isFirst = false
            await say(sentence, voice: voice)
        }
    }

    private func say(_ text: String, voice: AVSpeechSynthesisVoice?) async {
        stop()
        guard !Task.isCancelled else { return }
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                current = (id, nil, continuation)
                ScreenGuideSpokenWords.shared.begin(text)
                start(text, voice, id)
                // Cancelled between the check above and here.
                if Task.isCancelled { stop() }
            }
        } onCancel: {
            Task { @MainActor in self.stop(id) }
        }
    }

    private func start(_ text: String, _ voice: AVSpeechSynthesisVoice?, _ id: UUID) {
        // A new one each time: the system does not accept one twice.
        let utterance = AVSpeechUtterance(string: text)
        // Without a voice for the language, the system voice reads the text.
        utterance.voice = voice
        guard ScreenGuideDuplexHub.shared.status.withLock(\.isRunning) else {
            current?.utterance = ObjectIdentifier(utterance)
            return synthesizer.speak(utterance)
        }
        let chunks = ScreenGuideSpeechRenderer.render(utterance)
        playing = Task {
            let playback = await ScreenGuideDuplexHub.shared.play(chunks)
            guard !Task.isCancelled, let current, current.id == id else { return }
            // Other devices, or the microphone was closed: once more from the beginning.
            if playback == .interrupted { return start(text, voice, id) }
            self.current = nil
            current.continuation.resume()
        }
    }

    /// What the open microphone would hear when it begins.
    func stopOutsideDuplex() { if current?.utterance != nil { stop() } }

    private static func voice(for text: String) -> AVSpeechSynthesisVoice? {
        language(of: text).flatMap { language in
            voiceLanguage(
                language, macRegion: Locale.current.region?.identifier, voices: AVSpeechSynthesisVoice.speechVoices().map(\.language)
            )
        }.flatMap(AVSpeechSynthesisVoice.init(language:))
    }

    nonisolated static func language(of text: String) -> String? {
        guard let language = NLLanguageRecognizer.dominantLanguage(for: text), language != .undetermined else { return nil }
        return switch language {
        case .simplifiedChinese: "zh-CN"
        case .traditionalChinese: "zh-TW"
        default: language.rawValue
        }
    }

    /// A bare language gets an arbitrary region from the system, such as Canadian French.
    nonisolated static func voiceLanguage(_ language: String, macRegion: String?, voices: [String]) -> String? {
        ScreenGuideSpeechLocalePicker.pick(
            choice: nil, appLanguage: language, macRegion: macRegion, speech: voices, dictation: []
        )?.identifier
    }

    private func stop(_ id: UUID? = nil) {
        guard let current, id == nil || id == current.id else { return }
        self.current = nil
        playing?.cancel()
        playing = nil
        synthesizer.stopSpeaking(at: .immediate)
        current.continuation.resume()
    }

    private func ended(_ id: ObjectIdentifier) {
        guard let current, current.utterance == id else { return }
        self.current = nil
        current.continuation.resume()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in ended(id) }
    }
}
