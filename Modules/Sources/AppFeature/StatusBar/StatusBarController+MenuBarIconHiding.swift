//
//  StatusBarController+MenuBarIconHiding.swift
//  OnlySwitch
//

import AppKit
import Defines
import Extensions
import OSLog

extension StatusBarController {
    func configureMenuBarIconHiding() {
        let legacyApplier = LegacyMarkerVisibilityApplier { [weak self] isCollapsed in
            guard let self else { return }
            self.markItem?.length = isCollapsed ? MarkItemLength.collapse : MarkItemLength.normal
        }
        let source = SystemAXMenuBarSource(preferredDisplayBounds: { [weak self] in
            guard let self else { return .null }
            return self.displayBounds(of: self.markItem) ?? .null
        })
        let resolver = AXMenuBarVisibleItemResolver(
            markerScreenX: { [weak self] in self?.screenMidX(of: self?.markItem) },
            mainItemScreenX: { [weak self] in self?.screenMidX(of: self?.mainItem) },
            ownBundleIdentifier: { Bundle.main.bundleIdentifier },
            source: source
        )
        let nativeApplier = MenuBarClientCoreVisibilityApplier(
            bridge: LoggingMenuBarBridge(wrapping: privateMenuBarBridge)
        )
        nativeVisibilityApplier = nativeApplier
        menuBarIconHidingCoordinator = MenuBarIconHidingCoordinator(
            nativeApplier: nativeApplier,
            legacyApplier: legacyApplier,
            visibleItemResolver: resolver
        )

        let visibilityReader = MenuBarRowAXReader()
        menuBarIconHidingCoordinator.controlsPresent = { [weak self] in
            guard let self, self.isMarkItemValidPosition,
                  let bounds = self.displayBounds(of: self.markItem),
                  let markerX = self.screenMidX(of: self.markItem),
                  let mainX = self.screenMidX(of: self.mainItem) else { return false }
            return await visibilityReader.currentProcessControlsVisible(
                markerX: markerX, mainX: mainX, bounds: bounds,
                tolerance: AXMenuBarVisibleItemResolver.markerPositionTolerance
            )
        }
        menuBarIconHidingCoordinator.onControlLoss = { [weak self] in
            guard let self else { return }
            self.secondRow?.cancel()
            HideMenubarIconsSwitch.shared.recoverMissingControls(owner: self.menuBarTransitionOwner)
            Logger.statusBar.warning("Restored menu bar after losing OnlySwitch controls")
        }
        menuBarIconHidingCoordinator.controlsVisible = { [weak self] in
            // MenuBarAgent may still report the old layout when activation returns.
            // Re-read both controls after the system has had time to move them.
            for delay in [150, 250] {
                do {
                    try await Task.sleep(for: .milliseconds(delay))
                } catch { return false }
                guard let self, self.isMarkItemValidPosition, resolver.bothControlsVisible() else {
                    Logger.statusBar.warning("Reverting menu bar collapse because OnlySwitch controls are missing")
                    return false
                }
            }
            return true
        }

        secondRow = MenuBarSecondRowController(
            coordinator: menuBarIconHidingCoordinator,
            provider: .shared,
            anchor: { [weak self] in self?.markItem?.button }
        )
        secondRow?.onDividerChange = { [weak self] in self?.updateMarkButtonImage() }
        updateMarkButtonImage()
        HideMenubarIconsSwitch.shared.isActuallyExpanded = { [weak self] in
            self?.menuBarIconHidingCoordinator.appliedCollapse == false
        }
        let owner = menuBarTransitionOwner
        HideMenubarIconsSwitch.shared.installTransition(owner: owner) { [weak self] isCollapsed in
            guard let self else { throw MenuBarIconHidingError.nativeOperationFailed }
            self.secondRow?.cancel()
            try await self.menuBarIconHidingCoordinator.setCollapsed(isCollapsed)
        }
        observeMenuBarInterruptions()
    }

    private func observeMenuBarInterruptions() {
        // The legacy spacer has no watchdog that sleep or lock could mislead.
        guard menuBarIconHidingCoordinator.backend == .nativeVisibilityAssertion else { return }
        let monitor = MenuBarSessionMonitor(
            onSuspend: { [weak self] in
                self?.menuBarIconHidingCoordinator.suspendControlMonitoring()
            },
            onSettled: { [weak self] in
                self?.menuBarIconHidingCoordinator.resumeControlMonitoring()
                guard self?.menubarCollaspable == true else { return }
                if await HideMenubarIconsSwitch.shared.restoreAfterInterruption() {
                    Logger.statusBar.info("Hid menu bar icons again after an interruption")
                }
            }
        )
        monitor.startObserving()
        menuBarSessionMonitor = monitor
    }

    /// The collapse state a click on the marker asks for, or nil when the click changes nothing.
    /// A left click toggles hiding; a right click only hides, as it always has.
    static func markerClickTarget(isRightClick: Bool, isCollapsed: Bool) -> Bool? {
        if isRightClick {
            return isCollapsed ? nil : true
        }
        return !isCollapsed
    }

    private func screenMidX(of item: NSStatusItem?) -> CGFloat? {
        guard let button = item?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil)).midX
    }

    private func displayBounds(of item: NSStatusItem?) -> CGRect? {
        guard let screen = item?.button?.window?.screen,
              let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return nil }
        return CGDisplayBounds(CGDirectDisplayID(screenNumber.uint32Value))
    }

    var isMarkItemValidPosition:Bool {
        guard let mainItemX = screenMidX(of: mainItem), mainItemX.isFinite,
              let markItemX = screenMidX(of: markItem), markItemX.isFinite
        else { return false }
        guard let display = displayBounds(of: markItem), display == displayBounds(of: mainItem) else {
            return false
        }
        return mainItemX > markItemX
    }

    func restoreMenuBarIconHidingState() async {
        if isMenubarCollapse {
            for attempt in 0..<10 {
                guard isMarkItemValidPosition == false else { break }
                guard attempt < 9 else {
                    await recoverFromFailedMenuBarStartup()
                    return
                }
                do {
                    try await Task.sleep(for: .milliseconds(100))
                } catch {
                    return
                }
            }
        }

        // The menu bar can take a moment after launch to place OnlySwitch's items, and hiding is refused until it has.
        for attempt in 0..<Self.startupRestoreAttempts {
            do {
                try await HideMenubarIconsSwitch.shared.operateSwitch(isOn: isMenubarCollapse)
                return
            } catch {
                guard isMenubarCollapse, attempt < Self.startupRestoreAttempts - 1 else { break }
            }
            do {
                try await Task.sleep(for: Self.startupRestoreRetryDelay)
            } catch {
                return
            }
        }
        await recoverFromFailedMenuBarStartup()
    }

    static let startupRestoreAttempts = 20
    static let startupRestoreRetryDelay = Duration.milliseconds(250)

    private func recoverFromFailedMenuBarStartup() async {
        try? await menuBarIconHidingCoordinator.setCollapsed(false)
        HideMenubarIconsSwitch.shared.resetPersistedStateAfterFailedStartup()
    }
}
