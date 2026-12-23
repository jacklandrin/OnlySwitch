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
        frontContext: {
            let context = await ScreenGuideWindows.currentContext()
            return context.pid > 0 ? context : nil
        },
        capture: { try await ScreenGuideCapturer.capture($0, scope: $1) },
        elements: { context in
            // Without the window's frame, a label could be found in a minimised window or one on another Space.
            guard let frame = context.windowID.flatMap(ScreenGuideWindows.frame) else { return [] }
            return await ScreenGuideAXReader.shared.elements(pid: context.pid, windowFrame: frame)
        },
        windowFrame: { await ScreenGuideWindows.frontFrame(of: $0) }
    )

    @MainActor private static func openPrivacySettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
