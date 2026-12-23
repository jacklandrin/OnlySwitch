import AppKit
import ScreenGuide

extension ScreenGuideScreenClient {
    static let app = Self(
        hasScreenRecording: { CGPreflightScreenCaptureAccess() },
        requestScreenRecording: { _ = CGRequestScreenCaptureAccess() },
        openScreenRecordingSettings: { await openPrivacySettings("Privacy_ScreenCapture") },
        hasAccessibility: { AXIsProcessTrusted() },
        requestAccessibility: {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        },
        capture: { try await ScreenGuideCapturer.capture($0, scope: $1) },
        elements: { context in
            await ScreenGuideAXReader.shared.elements(
                pid: context.pid, windowFrame: context.windowID.flatMap(ScreenGuideWindows.frame)
            )
        },
        windowFrame: { ScreenGuideWindows.frame(of: $0) }
    )

    @MainActor private static func openPrivacySettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
