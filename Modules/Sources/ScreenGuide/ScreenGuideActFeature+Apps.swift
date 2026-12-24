import ComposableArchitecture
import CoreGraphics
import Extensions
import Foundation
import os

/// Opening and quitting apps as steps of a run, and changes of the app in front.
extension ScreenGuideActFeature {
    /// Opening an app, and then waiting for its window.
    static let appLimit: Duration = ScreenGuideAppFeature.workLimit + windowLimit
    static let windowLimit: Duration = .seconds(5)
    static let frontInterval: Duration = .milliseconds(100)
    static let quietChecks = 2
    /// Apps that were not found or are not allowed, in the whole run.
    static let maximumAppFailures = 3

    /// `pid` is nil when the Space changed.
    func frontChanged(_ state: inout State, to pid: Int32?) -> Effect<Action> {
        guard state.isRunning, state.pendingEnd == nil else { return .none }
        // An app that opens comes to the front, perhaps in another Space. The step looks for itself what is there.
        if case let .performing(step) = state.stage, step.operation.isAppStep { return .none }
        if pid == state.context.pid { return .none }
        // The news of another Space can come after the app has opened there, so only what is in front now counts.
        guard pid != nil else {
            return .run { [screen] send in await send(.frontChanged(screen.frontContext()?.pid ?? 0)) }
        }
        return stop(&state, .blocked(.leftApp))
    }

    func switchApp(_ state: State, _ step: ScreenGuideStep) -> Effect<Action> {
        let messages = state.messages
        let current = state.context
        let isStart = step.generation == 1 && state.startApp != nil
        return .merge(
            .run { [act, apps, screen, clock] send in
                let time = screenGuideStopwatch(clock)
                // No look has checked this before. An app that may not be operated can be left, as in any other run.
                let block = isStart ? await act.block(current) : nil
                try Task.checkCancellation()
                if let block, block != .deniedApp { return await send(.performed(step.id, .refused(block), time())) }
                let result = try await Self.result(
                    of: step.operation, messages: messages, current: current, apps: apps, screen: screen, clock: clock
                )
                await send(.performed(step.id, result, time()))
            },
            .run { [clock] send in
                try await clock.sleep(for: Self.appLimit)
                await send(.outOfTime(step.id))
            }
        )
        .cancellable(id: CancelID.step, cancelInFlight: true)
    }

    /// Opens or quits one app at most. The list of apps stays on this Mac.
    private static func result(
        of operation: ScreenGuideOperation, messages: [String], current: ScreenGuideContext, apps: ScreenGuideAppsClient,
        screen: ScreenGuideScreenClient, clock: any Clock<Duration>
    ) async throws -> ScreenGuideStepResult {
        let name: String
        let quits: Bool
        switch operation {
        case let .openApp(wanted): (name, quits) = (wanted, false)
        case let .quitApp(wanted): (name, quits) = (wanted, true)
        default: return .skipped
        }
        let candidates = await apps.candidates()
        // Stopped meanwhile: nothing is opened or quit.
        try Task.checkCancellation()
        guard let app = ScreenGuideAppResolver.chosen(name: name, among: candidates) else { return .switched(.noSuchApp, nil) }
        let isApp = { (bundleID: String?) in bundleID?.lowercased() == app.bundleID.lowercased() }

        guard quits else {
            guard !ScreenGuideActPolicy.isDenied(bundleID: app.bundleID, own: nil) else { return .switched(.deniedApp, nil) }
            let outcome = await apps.open(app)
            guard [.opened, .openUnconfirmed].contains(outcome) else { return .switched(.failed, nil) }
            let front = try await front(screen, clock) { isApp($0.bundleID) }
            return .switched(outcome == .opened ? .appOpened : .unconfirmed, front)
        }
        // Only an app that the user's own words name.
        let isNamed = messages.contains { message in
            ScreenGuideAppResolver.matches(question: message, name: name, among: candidates).contains { $0.bundleID == app.bundleID }
        }
        guard app.canQuit, isNamed else { return .switched(.deniedApp, nil) }
        switch await apps.quit(app) {
        case .didQuit:
            guard isApp(current.bundleID) else { return .switched(.appQuit, nil) }
            // The run goes on in whatever comes to the front now.
            return .switched(.appQuit, try await front(screen, clock) { $0.pid != current.pid })
        // It may be asking about unsaved changes.
        case .stillOpen: return .switched(.unconfirmed, nil)
        default: return .switched(.failed, nil)
        }
    }

    /// Waits for such an app in front with a window that has stopped moving. Without a window in time, it is taken as it is, and nil when it
    /// never came to the front.
    private static func front(
        _ screen: ScreenGuideScreenClient, _ clock: any Clock<Duration>, where isWanted: (ScreenGuideContext) -> Bool
    ) async throws -> ScreenGuideContext? {
        var found: ScreenGuideContext?
        var last: (id: UInt32, frame: CGRect?)?
        var quiet = 0
        for attempt in 0...Int(windowLimit / frontInterval) {
            if attempt > 0 { try await clock.sleep(for: frontInterval) }
            found = await screen.frontContext().flatMap { isWanted($0) ? $0 : nil }
            // Steps for a window that is still growing or sliding would be out of date at once.
            guard let id = found?.windowID else { (last, quiet) = (nil, 0); continue }
            let frame = await screen.windowFrame(id)
            quiet = last.map { $0.id == id && $0.frame == frame } == true ? quiet + 1 : 0
            last = (id, frame)
            if quiet == Self.quietChecks { break }
        }
        return found
    }

    /// After an app step the run trusts only what it found in front, not the notifications.
    func switched(
        _ state: inout State, _ step: ScreenGuideStep, _ outcome: ScreenGuideStepOutcome, _ context: ScreenGuideContext?
    ) -> Effect<Action> {
        state.record(step, outcome)
        if let end = state.pendingEnd { return finish(&state, end) }
        switch outcome {
        case .noSuchApp, .deniedApp:
            state.appFailures += 1
            if state.appFailures >= Self.maximumAppFailures { return finish(&state, .appUnavailable) }
        case .appOpened where context == nil:
            return finish(&state, .blocked(.leftApp))
        default: break
        }
        if let context {
            state.context = context
            state.hasApp = context.windowID != nil
        }
        // Nothing to do with progress in a window: the model learns from the outcome and may try another name.
        if [.appOpened, .appQuit, .noSuchApp, .deniedApp].contains(outcome) { state.last?.unchanged = 0 }
        state.summary?.end = .outcome(outcome)
        return look(&state)
    }
}
