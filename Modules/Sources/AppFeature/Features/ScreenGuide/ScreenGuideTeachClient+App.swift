import AppKit
import Carbon.HIToolbox
import ScreenGuide

extension ScreenGuideTeachClient {
    static let app: Self = {
        let eye = ScreenGuideTeachEye(
            reader: ScreenGuideSystemAXReader(), environment: { await environment() },
            windows: { ScreenGuideWindows.all(of: $0) }, openMenus: { ScreenGuideWindows.openMenus(of: $0) }
        )
        return Self(
            surroundings: { await eye.surroundings() },
            scene: { await eye.scene($0) },
            aim: { await eye.aim($0, $1, captured: $2) },
            watch: {
                AsyncStream { continuation in
                    let task = Task { @MainActor in
                        let clicks = ScreenGuideClickMonitor()
                        clicks.start()
                        defer { clicks.stop() }
                        while !Task.isCancelled {
                            continuation.yield(await eye.snapshot(clicks: clicks.take()))
                            try? await Task.sleep(for: ScreenGuideTeachWatch.interval)
                        }
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
            }
        )
    }()

    @MainActor private static func environment() -> ScreenGuideTeachEye<ScreenGuideSystemAXReader>.Environment {
        let context = ScreenGuideWindows.currentContext()
        return .init(
            context: context, bundleID: NSRunningApplication(processIdentifier: context.pid)?.bundleIdentifier,
            // Not thread safe, which is one reason to be on the main actor.
            isTrusted: AXIsProcessTrusted(), isSecureInputOn: IsSecureEventInputEnabled()
        )
    }
}
