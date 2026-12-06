import ApplicationServices
import Foundation
import os

enum RemoteTrackpadAccessibility {
    private static let hasPrompted = OSAllocatedUnfairLock(initialState: false)

    /// Returns whether the app is trusted for Accessibility. When `prompt` is true and the app is not
    /// trusted, shows the system prompt at most once per app run.
    static func isTrusted(prompt: Bool) -> Bool {
        if AXIsProcessTrusted() { return true }
        guard prompt else { return false }
        let shouldPrompt = hasPrompted.withLock { prompted -> Bool in
            guard prompted == false else { return false }
            prompted = true
            return true
        }
        guard shouldPrompt else { return false }
        // Value of kAXTrustedCheckOptionPrompt; the C global is not concurrency-safe to reference.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
