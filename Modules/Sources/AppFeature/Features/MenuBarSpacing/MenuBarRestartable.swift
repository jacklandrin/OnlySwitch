import Foundation

/// The decisions about which process an id names and what may be opened again. Pure, apart from building
/// the helper that outlives OnlySwitch.
enum MenuBarRestartable {
    struct ProcessID: Equatable {
        let bundleID: String
        let pid: pid_t
        let launchMilliseconds: Int64
    }

    /// An app that has to be opened once its process has exited.
    struct Handover: Equatable, Sendable {
        let pid: pid_t
        let bundle: URL
        /// Another instance was running, so a plain `open` would only bring that one forward.
        let newInstance: Bool
    }

    /// Names one process: a pid alone can be reused.
    static func id(bundleID: String, pid: pid_t, launchDate: Date) -> String {
        "\(bundleID)|\(pid)|\(Int64((launchDate.timeIntervalSince1970 * 1000).rounded()))"
    }

    static func parse(_ id: String) -> ProcessID? {
        let parts = id.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3, !parts[0].isEmpty, let pid = pid_t(parts[1]), pid > 0,
              let launched = Int64(parts[2]) else { return nil }
        return ProcessID(bundleID: String(parts[0]), pid: pid, launchMilliseconds: launched)
    }

    /// macOS runs a translocated app from a temporary mount that is gone once it quits.
    static func canReopen(_ bundle: URL) -> Bool {
        bundle.path.contains("/AppTranslocation/") == false
    }

    /// Only a process that did not exist when the quit was requested means the app came back. One that
    /// OnlySwitch opened replaces another instance of the same app.
    static func isRelaunched(
        oldPID: pid_t, before: Set<pid_t>, now: Set<pid_t>, openedByUs: Set<pid_t> = []
    ) -> Bool {
        now.subtracting(before).subtracting(openedByUs).subtracting([oldPID]).isEmpty == false
    }

    static func hadOtherInstance(oldPID: pid_t, before: Set<pid_t>) -> Bool {
        before.subtracting([oldPID]).isEmpty == false
    }

    /// Waits for each process to exit, for at most 10 minutes, then opens its bundle. The values are passed
    /// as arguments, so no path is ever read as shell code. `ps` only asks whether the process exists.
    private static let script = """
        opener="$1"; attempts="$2"; shift 2
        while [ "$#" -ge 3 ]; do
          (
            n=0
            while /bin/ps -p "$1" >/dev/null 2>&1 && [ "$n" -lt "$attempts" ]; do sleep 1; n=$((n+1)); done
            /bin/ps -p "$1" >/dev/null 2>&1 && exit 0
            if [ "$2" = 1 ]; then flags="-n"; else flags=""; fi
            "$opener" -g -j $flags "$3" || { sleep 3; "$opener" -g -j $flags "$3"; }
          ) &
          shift 3
        done
        wait
        """

    static func handoverHelper(_ apps: [Handover], opener: String = "/usr/bin/open", attempts: Int = 600) -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script, "reopen", opener, String(attempts)] + apps.flatMap {
            [String($0.pid), $0.newInstance ? "1" : "0", $0.bundle.path(percentEncoded: false)]
        }
        return process
    }
}
