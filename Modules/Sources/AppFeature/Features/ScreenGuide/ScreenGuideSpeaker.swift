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
    let activity = ScreenGuideSpeechActivity()
    private var current: (id: ObjectIdentifier, continuation: CheckedContinuation<Void, Never>)? {
        didSet { activity.set(current != nil) }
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
        let utterance = AVSpeechUtterance(string: text)
        // Without a voice for the language, the system voice reads the text.
        utterance.voice = voice
        let id = ObjectIdentifier(utterance)
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                current = (id, continuation)
                synthesizer.speak(utterance)
                // Cancelled between the check above and here.
                if Task.isCancelled { stop() }
            }
        } onCancel: {
            Task { @MainActor in self.stop(utterance: id) }
        }
    }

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

    private func stop(utterance: ObjectIdentifier? = nil) {
        guard let current, utterance == nil || utterance == current.id else { return }
        self.current = nil
        synthesizer.stopSpeaking(at: .immediate)
        current.continuation.resume()
    }

    private func ended(_ id: ObjectIdentifier) {
        guard let current, current.id == id else { return }
        self.current = nil
        current.continuation.resume()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in ended(id) }
    }
}
