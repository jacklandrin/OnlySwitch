import ComposableArchitecture
import SwiftUI

/// Everything between pressing the talk shortcut and sending the question.
struct ScreenGuideVoiceView: View {
    let store: StoreOf<ScreenGuideFeature>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch store.phase {
        case let .needsMicrophone(access):
            if access == .denied {
                message("Screen Guide Microphone Denied")
                HStack {
                    typeInstead
                    Button(text("Open System Settings")) { store.send(.voice(.openMicrophoneSettingsTapped)) }
                }
            } else {
                message("Screen Guide Microphone Message")
                HStack {
                    typeInstead
                    Button(text("Screen Guide Microphone Allow")) { store.send(.voice(.allowMicrophoneTapped)) }
                        .buttonStyle(.borderedProminent)
                }
            }
        case .speechUnsupported:
            message("Screen Guide Speech Unsupported")
            typeInstead
        case .needsSpeechDownload:
            message("Screen Guide Speech Download Message")
            HStack {
                typeInstead
                Button(text("Screen Guide Speech Download")) { store.send(.voice(.downloadTapped)) }
                    .buttonStyle(.borderedProminent)
            }
        case let .downloadingSpeech(progress):
            ProgressView(value: progress) { Text(text("Screen Guide Speech Downloading")) }
            Button(text("Cancel")) { store.send(.dismissTapped) }
        case let .listening(listening):
            live(listening.isRecording ? "Screen Guide Listening" : "Screen Guide Preparing", listening.transcript, listening.isRecording)
            // It is about the shortcut, which the phone does not use.
            if store.talker == .mac {
                Text(text("Screen Guide Release Hint")).font(.caption).foregroundStyle(.secondary)
            }
        case let .transcribing(transcript):
            live("Screen Guide Transcribing", transcript, false)
        case let .voiceFailed(failure):
            Label(text(failure.messageKey), systemImage: "mic.slash").fixedSize(horizontal: false, vertical: true)
            typeInstead
        default:
            EmptyView()
        }
    }

    /// Goes back to the text field, through the same checks as any new question.
    private var typeInstead: some View {
        Button(text("Screen Guide Type Instead")) { store.send(.retryTapped) }
    }

    @ViewBuilder private func live(_ key: String, _ transcript: String, _ isRecording: Bool) -> some View {
        Label {
            Text(text(key))
        } icon: {
            Image(systemName: isRecording ? "mic.fill" : "mic")
                .foregroundStyle(isRecording ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .symbolEffect(.pulse, isActive: isRecording && !reduceMotion)
        }
        if !transcript.isEmpty {
            Text(verbatim: transcript).lineLimit(6).truncationMode(.head).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func message(_ key: String) -> some View {
        Text(text(key)).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ key: String) -> String { ScreenGuideStrings.text(key) }
}
