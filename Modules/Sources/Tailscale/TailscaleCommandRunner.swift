#if os(macOS)
import Extensions
import Foundation

public typealias TailscaleCommandResult = BoundedCommandResult

public enum TailscaleCommandRunner {
    @concurrent public static func run(executable: URL, arguments: [String], timeout: Duration, onOutput: @escaping @Sendable (String) -> Void = { _ in }) async throws -> TailscaleCommandResult {
        do {
            return try await BoundedCommandRunner.run(
                executable: executable, arguments: arguments,
                // The app binary is both GUI and CLI. Without this it may start in
                // GUI mode when OnlySwitch is launched outside a terminal (#244).
                environment: ProcessInfo.processInfo.environment.merging(["TAILSCALE_BE_CLI": "1"]) { _, cli in cli },
                timeout: timeout, onOutput: onOutput
            )
        } catch let failure as BoundedCommandFailure {
            throw switch failure {
            case .unavailable: TailscaleError.unavailable
            case .timedOut: TailscaleError.timedOut
            case .outputLimit: TailscaleError.outputLimit
            case .failed: TailscaleError.commandFailed
            }
        }
    }
}
#endif
