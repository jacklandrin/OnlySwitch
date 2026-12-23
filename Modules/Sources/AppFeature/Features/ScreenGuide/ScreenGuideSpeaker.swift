import AppKit
import AVFAudio
import NaturalLanguage
import ScreenGuide

extension ScreenGuideSpeakerClient {
    static let app = Self(
        isVoiceOverOn: { NSWorkspace.shared.isVoiceOverEnabled },
        speak: { await ScreenGuideSpeaker.shared.speak($0) }
    )
}

@MainActor
final class ScreenGuideSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = ScreenGuideSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private var current: (id: ObjectIdentifier, continuation: CheckedContinuation<Void, Never>)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Returns when the text has been spoken, or at once when the task is cancelled.
    func speak(_ text: String) async {
        stop()
        guard !Task.isCancelled else { return }
        let utterance = AVSpeechUtterance(string: text)
        // Without a voice for the language, the system voice reads the text.
        utterance.voice = Self.language(of: text).flatMap { language in
            Self.voiceLanguage(
                language, macRegion: Locale.current.region?.identifier, voices: AVSpeechSynthesisVoice.speechVoices().map(\.language)
            )
        }.flatMap(AVSpeechSynthesisVoice.init(language:))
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
