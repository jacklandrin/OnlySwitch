import AppKit
import ApplicationServices
import Extensions
import OSLog

/// Pressing an item, then watching, moving and closing its popup.
extension MenuBarRowAXReader {
    /// The popup of one press, once found, and the writes made to move it.
    private struct Placement {
        var existing: [AXUIElement] = []
        var popup: AXUIElement?
        var foundAt = ContinuousClock.now
        var attempts = MenuBarPopupPlacement.Attempts()
    }

    func activate(
        _ item: MenuBarRowItem, action: MenuBarRowAX.ItemAction, context: MenuBarActivationContext
    ) async -> MenuBarRowAX.ActivationResult {
        let limit = ContinuousClock.now + .seconds(1)
        var layout = MenuBarRowAX.Layout()
        var stillOpen = false
        while ContinuousClock.now < limit && available(item) {
            deadline = limit
            let sample = target(item)
            if layout.ready(sample?.frame) {
                let matches = matches(item)
                guard let element = matches.first?.element else { return .unavailable }
                // An earlier popup may still be closing.
                stillOpen = menuState(element, item: item) == true
                if !stillOpen {
                    var failure = MenuBarRowAX.ActivationResult.unavailable
                    let existing = windows(of: context.tracker.owners) + popovers(of: context.tracker.owners)
                    let shouldObserve = layout.pressOnce(matching: matches.map(\.frame)) {
                        guard let menuOpen = menuState(element, item: item) else { return false }
                        guard !menuOpen else {
                            failure = .unconfirmed
                            return false
                        }
                        guard supportedActions(element).contains(action), ContinuousClock.now < limit,
                              available(item) else { return false }
                        // The baseline is taken only now, after the reveal and layout have settled.
                        guard context.tracker.beginPress() else {
                            failure = .unconfirmed
                            return false
                        }
                        let result = AXUIElementPerformAction(element, action.name as CFString)
                        if let error = MenuBarRowAX.MenuLifecycle.pressFailure(after: result) {
                            failure = error
                            return false
                        }
                        return true
                    }
                    guard shouldObserve else { return available(item) ? failure : .unconfirmed }
                    let closed = await waitForPopup(element, item: item, context: context, existing: existing)
                    return closed ? .finished : .unconfirmed
                }
            }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return .unconfirmed }
        }
        return available(item) && !stillOpen ? .unavailable : .unconfirmed
    }

    /// Gives the popup time to close by itself, then closes it once.
    func closePopup(_ item: MenuBarRowItem, tracker: MenuBarPopupTracker) async {
        for _ in 0..<6 {
            guard tracker.sample() == true else { return }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
        guard tracker.sample() == true, available(item) else { return }
        deadline = .now + .milliseconds(300)
        guard let element = unique(item)?.element else { return }
        if !item.isSystem, menuState(element, item: item) == true,
           let menu = children(element).first(where: { role($0) == kAXMenuRole as String }) {
            AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        } else {
            AXUIElementPerformAction(element, kAXPressAction as CFString)
        }
    }

    private func waitForPopup(
        _ element: AXUIElement, item: MenuBarRowItem, context: MenuBarActivationContext, existing: [AXUIElement]
    ) async -> Bool {
        var lifecycle = MenuBarPopupLifecycle()
        var placement = Placement(existing: existing)
        let start = ContinuousClock.now
        while available(item) {
            let elapsed = ContinuousClock.now - start
            // The deadline is shared with other calls, so it is renewed after every suspension.
            deadline = .now + .milliseconds(300)
            place(element, item: item, context: context, elapsed: elapsed, placement: &placement)
            let popup = context.tracker.sample()
            // System items expose no open state, so only their windows tell.
            let ax = item.isSystem ? nil : menuState(element, item: item)
            if lifecycle.finished(ax: ax, popup: popup) { return available(item) }
            if !lifecycle.opened, elapsed >= .seconds(1) { return false }
            // A popup that is still visible may be in use for as long as the user likes.
            if popup != true, elapsed >= .seconds(60) { return false }
            let interval = elapsed < .seconds(2) ? 50 : 200
            do { try await Task.sleep(for: .milliseconds(interval)) } catch { return false }
        }
        return false
    }

    /// Finds the popup and moves it below the row. Native menus are never touched.
    private func place(
        _ element: AXUIElement, item: MenuBarRowItem, context: MenuBarActivationContext,
        elapsed: Duration, placement: inout Placement
    ) {
        if placement.popup == nil, elapsed < .seconds(2),
           let found = popup(of: element, item: item, tracker: context.tracker, existing: placement.existing) {
            placement.popup = found
            placement.foundAt = .now
        }
        guard let popup = placement.popup, let anchor = context.anchor,
              ContinuousClock.now - placement.foundAt <= .milliseconds(500),
              let current = frame(popup) else { return }
        let origin = MenuBarPopupPlacement.origin(size: current.size, anchor: anchor)
        guard var point = placement.attempts.next(
            current: current.origin, target: origin, elapsed: ContinuousClock.now - placement.foundAt
        ) else { return }
        var settable = DarwinBoolean(false)
        var status = AXUIElementIsAttributeSettable(popup, kAXPositionAttribute as CFString, &settable)
        if status == .success, settable.boolValue, let value = AXValueCreate(.cgPoint, &point) {
            status = AXUIElementSetAttributeValue(popup, kAXPositionAttribute as CFString, value)
        }
        if status != .success {
            Logger.statusBar.debug("Could not move a popup: \(status.rawValue)")
        }
    }

    private func popup(
        of element: AXUIElement, item: MenuBarRowItem, tracker: MenuBarPopupTracker, existing: [AXUIElement]
    ) -> AXUIElement? {
        if let popover = children(element).first(where: { role($0) == kAXPopoverRole as String }) {
            return popover
        }
        // The app may already have shown a popover of its own before the press.
        if let popover = popovers(of: tracker.owners).first(where: { popover in
            !existing.contains { CFEqual($0, popover) }
        }) {
            return popover
        }
        if !item.isSystem, menuState(element, item: item) == true, hasMenuChild(element) == true { return nil }
        let created = windows(of: tracker.owners).filter { window in
            role(window) != kAXMenuRole as String && !existing.contains { CFEqual($0, window) }
        }
        let onScreen = tracker.candidates()
        guard !created.isEmpty, !onScreen.isEmpty else { return nil }
        let matches = created.compactMap { window -> (AXUIElement, MenuBarPopupWindow)? in
            // Sizes differ while a popup animates, so bounds only decide between several candidates.
            if created.count == 1, onScreen.count == 1 { return (window, onScreen[0]) }
            guard let bounds = frame(window) else { return nil }
            let paired = onScreen.filter { Self.matching($0.frame, bounds) }
            return paired.count == 1 ? (window, paired[0]) : nil
        }
        guard matches.count == 1, let (window, shown) = matches.first else { return nil }
        if shown.layer < Int(CGWindowLevelForKey(.mainMenuWindow)) {
            // An app's main window must stay where it is, even one that floats above others.
            let subrole: String? = read(window, kAXSubroleAttribute)
            guard let subrole, subrole != kAXStandardWindowSubrole as String else { return nil }
            tracker.approve(shown.id)
        }
        return window
    }

    private static func matching(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 1 && abs(lhs.minY - rhs.minY) <= 1 &&
            abs(lhs.width - rhs.width) <= 1 && abs(lhs.height - rhs.height) <= 1
    }

    private func windows(of owners: Set<pid_t>) -> [AXUIElement] {
        owners.flatMap { pid -> [AXUIElement] in
            read(AXUIElementCreateApplication(pid), kAXWindowsAttribute) ?? []
        }
    }

    private func popovers(of owners: Set<pid_t>) -> [AXUIElement] {
        owners.flatMap { children(AXUIElementCreateApplication($0)) }
            .filter { role($0) == kAXPopoverRole as String }
    }

    private func children(_ element: AXUIElement) -> [AXUIElement] {
        read(element, kAXChildrenAttribute) ?? []
    }

    private func role(_ element: AXUIElement) -> String? {
        read(element, kAXRoleAttribute)
    }

    private func menuState(_ element: AXUIElement, item: MenuBarRowItem) -> Bool? {
        // System items expose no open state and no menu child.
        if item.isSystem { return systemMenuOpen() }
        return MenuBarRowAX.MenuLifecycle.isOpen(
            expanded: read(element, kAXExpandedAttribute),
            selected: read(element, kAXSelectedAttribute),
            hasMenu: hasMenuChild(element)
        )
    }

    /// Control Center draws system menus at the pop-up menu level. Needs no screen permission.
    private func systemMenuOpen() -> Bool? {
        let owners = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter")
            .map(\.processIdentifier))
        guard !owners.isEmpty, let windows = MenuBarPopupTracker.onScreenWindows() else { return nil }
        return windows.contains { $0.layer == 101 && owners.contains($0.pid) }
    }

    private func hasMenuChild(_ element: AXUIElement) -> Bool? {
        guard let children: [AXUIElement] = read(element, kAXChildrenAttribute) else { return nil }
        for child in children {
            guard let role: String = read(child, kAXRoleAttribute) else { return nil }
            if role == kAXMenuRole as String { return true }
        }
        return false
    }
}
