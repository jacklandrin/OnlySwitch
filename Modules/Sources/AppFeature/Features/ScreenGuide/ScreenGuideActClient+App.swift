import AppKit
import Carbon.HIToolbox
import Extensions
import os
import ScreenGuide

extension ScreenGuideActClient {
    static let app: Self = {
        let clock = ContinuousClock()
        let engine = ScreenGuideActEngine(
            backend: ScreenGuideSystemAX(), windows: { ScreenGuideWindows.all(of: $0) }, environment: { await environment(of: $0) },
            clock: clock
        )
        return Self(
            isAvailable: { context in
                let environment = await environment(of: context.pid)
                return environment.isTrusted
                    && !ScreenGuideActPolicy.isDenied(bundleID: environment.bundleID, own: environment.ownBundleID)
            },
            observe: { run, generation, context in
                var observation = try await engine.observe(run: run, generation: generation, pid: context.pid)
                // The front window can differ from the one the question was about.
                var current = context
                current.windowID = observation.windowID
                let captureTime = screenGuideStopwatch(clock)
                observation.jpeg = try await ScreenGuideCapturer.capture(current, scope: .window).jpeg
                var timings = ScreenGuideTimings()
                timings.add(.stepCapture, captureTime())
                Logger.screenGuide.info("Act look timings: \(timings.summary, privacy: .public)")
                return observation
            },
            perform: { run, step in await engine.perform(run: run, step: step, pid: step.facts.pid) },
            stop: { engine.stop($0) }
        )
    }()

    @MainActor private static func environment(of pid: pid_t) -> ScreenGuideActEnvironment {
        ScreenGuideActEnvironment(
            targetPID: pid, frontPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, ownBundleID: Bundle.main.bundleIdentifier,
            // Not thread safe, which is one reason to be on the main actor.
            isTrusted: AXIsProcessTrusted(), isSecureInputOn: IsSecureEventInputEnabled()
        )
    }
}
