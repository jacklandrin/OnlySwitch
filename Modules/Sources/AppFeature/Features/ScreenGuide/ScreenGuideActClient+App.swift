import AppKit
import Carbon.HIToolbox
import ScreenGuide

extension ScreenGuideActClient {
    static let app: Self = {
        let clock = ContinuousClock()
        let engine = ScreenGuideActEngine(
            backend: ScreenGuideSystemAX(), windows: { ScreenGuideWindows.all(of: $0) }, environment: { await environment(of: $0) },
            clock: clock,
            pointer: ScreenGuidePointerTools(
                pointing: ScreenGuideMouse(), owners: { await ScreenGuideWindows.owners(at: $0) },
                displays: { ScreenGuideWindows.displays() }
            )
        )
        return Self(
            isAvailable: { context in
                let environment = await environment(of: context.pid)
                return environment.isTrusted
                    && !ScreenGuideActPolicy.isDenied(bundleID: environment.bundleID, own: environment.ownBundleID)
            },
            block: { ScreenGuideActPolicy.block(in: await environment(of: $0.pid)) },
            observe: { run, generation, context in try await engine.observe(run: run, generation: generation, pid: context.pid) },
            picture: { _, context, windowID in
                // The model may have asked for it a while after the window was read.
                if let block = ScreenGuideActPolicy.block(in: await environment(of: context.pid)) {
                    throw ScreenGuideActEnd.blocked(block)
                }
                var current = context
                current.windowID = windowID
                return try await ScreenGuideCapturer.capture(current, scope: .window).jpeg
            },
            // The coordinator knows the pet.
            petPicture: { nil },
            pointerFacts: { run, step in try await engine.pointerFacts(run: run, step: step, pid: step.facts.pid) },
            perform: { run, step in await engine.perform(run: run, step: step, pid: step.facts.pid) },
            stop: { engine.stop($0) }
        )
    }()

    @MainActor static func environment(of pid: pid_t) -> ScreenGuideActEnvironment {
        ScreenGuideActEnvironment(
            targetPID: pid, frontPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, ownBundleID: Bundle.main.bundleIdentifier,
            // Not thread safe, which is one reason to be on the main actor.
            isTrusted: AXIsProcessTrusted(), isSecureInputOn: IsSecureEventInputEnabled()
        )
    }
}
