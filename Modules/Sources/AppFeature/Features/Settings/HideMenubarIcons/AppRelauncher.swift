import AppKit
import Extensions
import OSLog

/// Quits the app and opens the same copy again, which macOS needs before a running app sees a new
/// Screen Recording permission.
enum AppRelauncher {
    /// Waits up to 30 seconds for the process to exit, then opens the app. The values are passed as
    /// arguments, so no path is ever read as shell code. `open` can fail while Launch Services still
    /// lists the old process, hence the second attempt.
    private static let script = """
        n=0
        while kill -0 "$1" 2>/dev/null && [ "$n" -lt 150 ]; do sleep 0.2; n=$((n+1)); done
        "$3" "$2" || { sleep 1; "$3" "$2"; }
        """

    static func helper(waitingFor pid: pid_t, opening app: URL, with opener: String = "/usr/bin/open") -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script, "relaunch", String(pid), app.path(percentEncoded: false), opener]
        return process
    }

    /// Keeps the app running when the helper cannot start, or while apps are being reopened for the menu
    /// bar spacing.
    @MainActor static func relaunch(
        isReopeningApps: @MainActor () -> Bool = { SettingsVM.shared.menuBarSpacingStore.isApplying }
    ) -> Bool {
        guard isReopeningApps() == false else { return false }
        do {
            try helper(waitingFor: ProcessInfo.processInfo.processIdentifier, opening: Bundle.main.bundleURL).run()
        } catch {
            Logger.app.error("Could not start the relaunch helper: \(error.localizedDescription)")
            return false
        }
        onRunLoop { NSApp.terminate(nil) }
        return true
    }

    /// Runs the work directly on the main run loop. `terminate` waits in a nested run loop for an answer
    /// that needs the main queue, and the main queue stands still while it is running the caller, as it
    /// is for every main-actor task.
    @MainActor static func onRunLoop(_ work: @escaping @MainActor () -> Void) {
        RunLoop.main.perform { MainActor.assumeIsolated { work() } }
    }
}
