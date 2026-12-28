import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarControlMonitoringSuspensionTests {
    private let native = VisibilitySpy()

    private func coordinator() -> MenuBarIconHidingCoordinator {
        MenuBarIconHidingCoordinator(
            operatingSystemMajorVersion: { 27 },
            nativeApplier: native,
            legacyApplier: VisibilitySpy(),
            visibleItemResolver: native
        )
    }

    private func provider(for controller: MenuBarIconHidingCoordinator) -> HideMenubarIconsSwitch {
        let provider = HideMenubarIconsSwitch(transition: { _ in }, persistedState: false)
        let owner = UUID()
        provider.isButtonPositionValid = { true }
        provider.isPointerInMenuBar = { false }
        provider.isActuallyExpanded = { controller.appliedCollapse == false }
        provider.installTransition(owner: owner) { try await controller.setCollapsed($0) }
        controller.onControlLoss = { [weak provider] in provider?.recoverMissingControls(owner: owner) }
        return provider
    }

    @Test("Controls missing only while suspended leave the bar hidden after resuming")
    func missingWhileSuspendedStaysCollapsed() async throws {
        let controller = coordinator()
        let provider = provider(for: controller)
        controller.controlsPresent = { false }
        try await provider.operateSwitch(isOn: true)
        // A miss just before sleep must not combine with one just after wake.
        await controller.verifyControlVisibility()

        controller.suspendControlMonitoring()
        await controller.verifyControlVisibility()
        await controller.verifyControlVisibility()
        controller.resumeControlMonitoring()
        await controller.verifyControlVisibility()
        controller.controlsPresent = { true }
        await controller.verifyControlVisibility()

        #expect(controller.appliedCollapse == true)
        #expect(await provider.currentStatus())
        #expect(native.requests == [.collapse(native.visibleItems)])
    }

    @Test("Hiding lost just before the sleep notification is restored after wake")
    func lossBeforeSuspensionIsRestored() async throws {
        let controller = coordinator()
        let provider = provider(for: controller)
        controller.controlsPresent = { false }
        try await provider.operateSwitch(isOn: true)
        await controller.verifyControlVisibility()
        await controller.verifyControlVisibility()
        #expect(await provider.currentStatus() == false)

        controller.suspendControlMonitoring()
        controller.controlsPresent = { true }
        controller.resumeControlMonitoring()
        await provider.restoreAfterInterruption(retryDelay: .zero)

        #expect(controller.appliedCollapse == true)
        #expect(await provider.currentStatus())
        #expect(native.requests == [.collapse(native.visibleItems), .expand, .collapse(native.visibleItems)])
    }

    @Test("A genuine loss after resuming still rolls back")
    func genuineLossAfterResume() async throws {
        let controller = coordinator()
        let provider = provider(for: controller)
        controller.controlsPresent = { false }
        try await provider.operateSwitch(isOn: true)
        controller.suspendControlMonitoring()
        controller.resumeControlMonitoring()

        await controller.verifyControlVisibility()
        await controller.verifyControlVisibility()

        #expect(controller.appliedCollapse == false)
        #expect(await provider.currentStatus() == false)
        #expect(native.requests == [.collapse(native.visibleItems), .expand])
    }

    @Test("A collapse made while suspended is not monitored until resuming")
    func collapseWhileSuspended() async throws {
        let controller = coordinator()
        var samples = 0
        controller.controlsPresent = {
            samples += 1
            return true
        }
        controller.suspendControlMonitoring()
        try await controller.setCollapsed(true)
        await controller.verifyControlVisibility()
        #expect(samples == 0)

        controller.resumeControlMonitoring()
        await controller.verifyControlVisibility()
        #expect(samples == 1)
    }

    @Test("Resuming an expanded bar starts no monitoring")
    func resumeWhileExpanded() async throws {
        let controller = coordinator()
        controller.controlsPresent = {
            Issue.record("Unexpected visibility poll while expanded")
            return false
        }
        try await controller.setCollapsed(true)
        controller.suspendControlMonitoring()
        try await controller.setCollapsed(false)
        controller.resumeControlMonitoring()
        await controller.verifyControlVisibility()
        #expect(native.requests == [.collapse(native.visibleItems), .expand])
    }

    @Test("Resuming without a suspension keeps the recorded miss")
    func resumeWithoutSuspension() async throws {
        let controller = coordinator()
        controller.controlsPresent = { false }
        try await controller.setCollapsed(true)
        await controller.verifyControlVisibility()
        controller.resumeControlMonitoring()
        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == false)
    }

    @Test("A sample in flight when monitoring is suspended cannot release the assertion")
    func inFlightSampleDoesNotRelease() async throws {
        let controller = coordinator()
        controller.onControlLoss = { Issue.record("Unexpected loss from an outdated sample") }
        controller.controlsPresent = { false }
        try await controller.setCollapsed(true)
        await controller.verifyControlVisibility()

        controller.controlsPresent = { [weak controller] in
            controller?.suspendControlMonitoring()
            return false
        }
        await controller.verifyControlVisibility()

        #expect(controller.appliedCollapse == true)
        #expect(native.requests == [.collapse(native.visibleItems)])
    }

    @Test("A sample in flight across a suspension does not count as a miss for the new monitor")
    func inFlightSampleDoesNotCount() async throws {
        let controller = coordinator()
        controller.controlsPresent = { [weak controller] in
            controller?.suspendControlMonitoring()
            controller?.resumeControlMonitoring()
            return false
        }
        try await controller.setCollapsed(true)
        await controller.verifyControlVisibility()

        controller.controlsPresent = { false }
        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == true)
        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == false)
    }
}

@MainActor
struct MenuBarInterruptionRestoreTests {
    enum UserChange: CaseIterable, Sendable {
        case duringFailingAttempt, duringSucceedingAttempt, duringRetryDelay
    }

    enum AutoCollapseCase: CaseIterable, Sendable {
        case failedWhileLocked, menuProtected, lostAndStillFailing
    }

    /// Records the requested transitions, failing the first `failures` attempts to hide.
    @MainActor
    private final class Backend {
        var failures = 0
        var requests: [Bool] = []
        var beforeHiding: (() async -> Void)?

        func apply(_ collapsed: Bool) async throws {
            requests.append(collapsed)
            guard collapsed else { return }
            await beforeHiding?()
            guard failures > 0 else { return }
            failures -= 1
            throw MenuBarIconHidingError.invalidMarkerPosition
        }
    }

    private let backend = Backend()
    private let owner = UUID()

    private func provider(collapsed: Bool) -> HideMenubarIconsSwitch {
        let provider = HideMenubarIconsSwitch(transition: { _ in }, persistedState: collapsed)
        provider.isButtonPositionValid = { true }
        provider.isPointerInMenuBar = { false }
        provider.installTransition(owner: owner) { [backend] in try await backend.apply($0) }
        return provider
    }

    private func providerAfterLoss() -> HideMenubarIconsSwitch {
        let provider = provider(collapsed: true)
        provider.recoverMissingControls(owner: owner)
        return provider
    }

    @Test("Restoring retries until hiding succeeds")
    func retriesUntilHidden() async {
        let provider = providerAfterLoss()
        backend.failures = 2
        await provider.restoreAfterInterruption(attempts: 3, retryDelay: .zero)
        #expect(backend.requests == [true, true, true])
        #expect(await provider.currentStatus())

        // The loss is resolved, so another wake has nothing to restore.
        await provider.restoreAfterInterruption(attempts: 3, retryDelay: .zero)
        #expect(backend.requests.count == 3)
    }

    @Test("When every attempt fails the bar stays shown and the next wake tries again")
    func exhaustedAttemptsAreRetriedOnNextWake() async {
        let provider = providerAfterLoss()
        backend.failures = 2
        await provider.restoreAfterInterruption(attempts: 2, retryDelay: .zero)
        #expect(backend.requests == [true, true])
        #expect(await provider.currentStatus() == false)
        #expect(provider.protectsOpenMenu)

        await provider.restoreAfterInterruption(attempts: 2, retryDelay: .zero)
        #expect(backend.requests == [true, true, true])
        #expect(await provider.currentStatus())
    }

    @Test("Expanding by choice after a loss is not undone", arguments: [false, true])
    func userExpansionClearsLoss(manualInteraction: Bool) async throws {
        let provider = providerAfterLoss()
        if manualInteraction {
            await provider.keepExpandedForManualInteraction()
        } else {
            try await provider.operateSwitch(isOn: false)
        }
        await provider.restoreAfterInterruption(retryDelay: .zero)
        #expect(backend.requests == [false])
        #expect(await provider.currentStatus() == false)
    }

    @Test("A user change while restoring wins and stops the attempts", arguments: UserChange.allCases)
    func userChangeDuringRestoreWins(change: UserChange) async {
        let provider = providerAfterLoss()
        var userTask: Task<Void, Never>?
        backend.failures = change == .duringSucceedingAttempt ? 0 : 1
        backend.beforeHiding = { [backend, weak provider] in
            backend.beforeHiding = nil
            if change == .duringRetryDelay {
                // Runs once the failed attempt gives up the main actor to wait.
                userTask = Task { try? await provider?.operateSwitch(isOn: false) }
            } else {
                try? await provider?.operateSwitch(isOn: false)
            }
        }
        await provider.restoreAfterInterruption(attempts: 3, retryDelay: .milliseconds(50))
        await userTask?.value
        #expect(backend.requests == [true, false])
        #expect(await provider.currentStatus() == false)
    }

    @Test("A failed request to hide after a loss is still retried on the next wake")
    func failedUserHideKeepsLoss() async {
        let provider = providerAfterLoss()
        backend.failures = 1
        try? await provider.operateSwitch(isOn: true)
        #expect(await provider.currentStatus() == false)

        await provider.restoreAfterInterruption(retryDelay: .zero)
        #expect(await provider.currentStatus())
    }

    @Test("Hiding that could not be restored at launch is retried on the next wake", arguments: [false, true])
    func failedStartupIsRestored(activationFails: Bool) async {
        let provider = provider(collapsed: true)
        if activationFails {
            provider.isActuallyExpanded = { true }
            backend.failures = 1
            try? await provider.operateSwitch(isOn: true)
        }
        provider.resetPersistedStateAfterFailedStartup()
        #expect(await provider.currentStatus() == false)

        await provider.restoreAfterInterruption(retryDelay: .zero)
        #expect(await provider.currentStatus())
    }

    @Test("Restoring waits for the pointer to leave the menu bar without using up attempts")
    func waitsForPointer() async {
        let provider = providerAfterLoss()
        var checks = 0
        provider.isPointerInMenuBar = { [backend] in
            checks += 1
            #expect(backend.requests.isEmpty)
            return checks <= 3
        }
        await provider.restoreAfterInterruption(attempts: 1, retryDelay: .zero)
        #expect(checks == 4)
        #expect(backend.requests == [true])
        #expect(await provider.currentStatus())
    }

    @Test("Restoring an already hidden bar does nothing")
    func alreadyCollapsed() async {
        let provider = provider(collapsed: true)
        await provider.restoreAfterInterruption(retryDelay: .zero)
        #expect(backend.requests.isEmpty)
        #expect(await provider.currentStatus())
    }

    // Serialized because every case borrows the shared auto-collapse preference.
    @Test("Without a loss, only the ordinary auto-collapse timer is re-armed",
          .serialized, arguments: AutoCollapseCase.allCases)
    func autoCollapseTimer(scenario: AutoCollapseCase) async {
        let preferences = Preferences.shared
        let originalTime = preferences.autoCollapseMenubarTime
        // Long enough that the timer never fires during the test.
        preferences.autoCollapseMenubarTime = 3600
        defer { preferences.autoCollapseMenubarTime = originalTime }

        let provider = scenario == .lostAndStillFailing ? providerAfterLoss() : provider(collapsed: false)
        // Stops the timer and the pointer tracker.
        defer { provider.protectOpenMenu(true) }
        switch scenario {
        case .failedWhileLocked:
            backend.failures = 1
            try? await provider.operateSwitch(isOn: true)
        case .menuProtected:
            await provider.keepExpandedForManualInteraction()
        case .lostAndStillFailing:
            backend.failures = 1
        }
        let requestsBefore = backend.requests
        #expect(provider.isAutoCollapseScheduled == false)

        await provider.restoreAfterInterruption(attempts: 1, retryDelay: .zero)

        #expect(provider.isAutoCollapseScheduled == (scenario == .failedWhileLocked))
        #expect(backend.requests == requestsBefore + (scenario == .lostAndStillFailing ? [true] : []))
        #expect(await provider.currentStatus() == false)
    }
}

@MainActor
struct MenuBarSessionMonitorTests {
    typealias Event = MenuBarSessionMonitor.Event

    @MainActor
    private final class Log {
        var suspensions = 0
        var settles = 0
        var cancelledSettles = 0
        var settled = 0
    }

    private let log = Log()

    private func monitor() -> MenuBarSessionMonitor {
        MenuBarSessionMonitor(
            settle: { [log] in
                log.settles += 1
                try Task.checkCancellation()
            },
            onSuspend: { [log] in log.suspensions += 1 },
            onSettled: { [log] in log.settled += 1 }
        )
    }

    /// Lets tasks already queued on the main actor run.
    private func drain() async {
        for _ in 0..<20 { await Task.yield() }
    }

    @Test("Each interruption blocks settling until its matching event", arguments: [
        (Event.systemWillSleep, Event.systemDidWake),
        (.displaysDidSleep, .displaysDidWake),
        (.sessionDidResign, .sessionDidBecomeActive),
        (.screenLocked, .screenUnlocked),
        (.systemWillSleep, .displaysDidWake),
    ])
    func matchingEventSettles(start: Event, end: Event) async {
        let monitor = monitor()
        monitor.handle(start)
        await drain()
        #expect(log.suspensions == 1)
        #expect(log.settles == 0)

        monitor.handle(end)
        await drain()
        #expect(log.suspensions == 2)
        #expect(log.settled == 1)
    }

    @Test("Blockers are independent", arguments: [
        [Event.systemWillSleep, .displaysDidSleep, .systemDidWake],
        [.sessionDidResign, .displaysDidSleep, .sessionDidBecomeActive],
        [.screenLocked, .sessionDidResign, .sessionDidBecomeActive],
        [.screenLocked, .screensChanged],
    ])
    func remainingBlockerPreventsSettling(events: [Event]) async {
        let monitor = monitor()
        for event in events {
            monitor.handle(event)
            await drain()
        }
        #expect(log.suspensions == events.count)
        #expect(log.settles == 0)
        #expect(log.settled == 0)
    }

    @Test("Waking while locked settles only after unlocking")
    func wakeWhileLocked() async {
        let monitor = monitor()
        for event in [Event.screenLocked, .displaysDidSleep, .systemWillSleep, .systemDidWake, .displaysDidWake] {
            monitor.handle(event)
        }
        await drain()
        #expect(log.settles == 0)

        monitor.handle(.screenUnlocked)
        await drain()
        #expect(log.suspensions == 6)
        #expect(log.settled == 1)
    }

    @Test("Unlocking clears every blocker")
    func unlockClearsEverything() async {
        let monitor = monitor()
        for event in [Event.systemWillSleep, .displaysDidSleep, .sessionDidResign, .screenLocked, .screenUnlocked] {
            monitor.handle(event)
        }
        await drain()
        #expect(log.settled == 1)
    }

    @Test("A new event replaces a pending settle", arguments: [Event.screensChanged, .screenLocked])
    func newEventCancelsPendingSettle(event: Event) async {
        let monitor = MenuBarSessionMonitor(
            settle: { [log] in
                log.settles += 1
                guard log.settles == 1 else { return }
                // Stays pending until cancelled; bounded so that a missing cancellation cannot hang the test.
                for _ in 0..<10_000 where Task.isCancelled == false { await Task.yield() }
                guard Task.isCancelled else { return }
                log.cancelledSettles += 1
                throw CancellationError()
            },
            onSuspend: { [log] in log.suspensions += 1 },
            onSettled: { [log] in log.settled += 1 }
        )
        monitor.handle(.screensChanged)
        await drain()
        #expect(log.settles == 1)
        #expect(log.settled == 0)

        monitor.handle(event)
        await drain()
        #expect(log.suspensions == 2)
        #expect(log.cancelledSettles == 1)
        #expect(log.settled == (event == .screensChanged ? 1 : 0))
    }
}
