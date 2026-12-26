import AppKit
import AVFoundation
import Extensions
import ScreenGuide

extension ScreenGuideVoiceClient {
    static var app: Self {
        guard #available(macOS 26.0, *) else {
            return Self(
                microphone: { .denied }, requestMicrophone: {}, openMicrophoneSettings: {}, supportedLocales: { [] },
                readiness: { _ in .unsupported }, download: { _ in .finished() }, listen: { _, _ in .finished() }, finish: { _ in }, duplex: { .finished }, pauseOpen: {}
            )
        }
        return Self(
            microphone: {
                switch AVCaptureDevice.authorizationStatus(for: .audio) {
                case .authorized: .allowed
                case .notDetermined: .undetermined
                default: .denied
                }
            },
            requestMicrophone: { _ = await AVCaptureDevice.requestAccess(for: .audio) },
            openMicrophoneSettings: {
                await MainActor.run {
                    guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") else { return }
                    _ = NSWorkspace.shared.open(url)
                }
            },
            supportedLocales: { await ScreenGuideSpeechModels.supportedLocales() },
            readiness: { await ScreenGuideSpeechModels.readiness(choice: $0, appLanguage: Bundle.currentLanguage()) },
            download: { ScreenGuideSpeechModels.download($0) },
            listen: { ScreenGuideVoiceSession.shared.listen($0, $1) },
            finish: { source in
                switch source {
                case .mac, .open: await ScreenGuideVoiceSession.shared.finish()
                // `RemoteSkywalkVoiceController` has already ended the audio, at the moment of the release.
                case .remote: break
                }
            },
            duplex: { ScreenGuideDuplexHub.shared.run() },
            pauseOpen: { await ScreenGuideDuplexHub.shared.forget() }
        )
    }
}
