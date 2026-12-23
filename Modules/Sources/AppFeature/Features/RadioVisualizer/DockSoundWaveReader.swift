import AppKit
import ApplicationServices

/// Keep synchronous AX calls and all AX objects off the main actor. Never request trust here.
actor DockSoundWaveReader {
    func placement(screens: [CGRect]) -> DockSoundWavePlacement? {
        guard !screens.isEmpty, !Task.isCancelled, AXIsProcessTrusted(),
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
                .first?.processIdentifier, pid > 0 else { return nil }

        let dock = AXUIElementCreateApplication(pid)
        var raw: CFArray?
        guard AXUIElementSetMessagingTimeout(dock, 0.1) == .success,
              AXUIElementCopyAttributeValues(dock, kAXChildrenAttribute as CFString, 0, 8, &raw) == .success,
              let children = raw as? [AXUIElement] else { return nil }

        let deadline = ContinuousClock.now + .milliseconds(150)
        for child in children {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return nil }
            guard let frame = listFrame(child) else { continue }
            return DockSoundWavePlacement.resolve(
                axFrame: frame, screens: screens, dockHit: isDockVisible(at: frame, pid: pid) && !Task.isCancelled
            )
        }
        return nil
    }

    private func listFrame(_ element: AXUIElement) -> CGRect? {
        let attributes = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute] as CFArray
        var raw: CFArray?
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXUIElementSetMessagingTimeout(element, 0.1) == .success,
              AXUIElementCopyMultipleAttributeValues(element, attributes, [], &raw) == .success,
              let values = raw as? [AnyObject], values.count == 3,
              values[0] as? String == kAXListRole,
              CFGetTypeID(values[1]) == AXValueGetTypeID(), CFGetTypeID(values[2]) == AXValueGetTypeID(),
              AXValueGetValue(values[1] as! AXValue, .cgPoint, &point),
              AXValueGetValue(values[2] as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    private func isDockVisible(at frame: CGRect, pid: pid_t) -> Bool {
        // Setting a timeout on the system-wide element would alter every AX client in OnlySwitch.
        // Check the hit's PID before reading any attribute so no other app's content is queried.
        var hit: AXUIElement?
        var owner: pid_t = 0
        var role: CFTypeRef?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(frame.midX),
                                               Float(frame.midY), &hit) == .success,
              let hit, AXUIElementGetPid(hit, &owner) == .success, owner == pid,
              AXUIElementSetMessagingTimeout(hit, 0.1) == .success,
              AXUIElementCopyAttributeValue(hit, kAXRoleAttribute as CFString, &role) == .success,
              let role = role as? String else { return false }
        return role == kAXDockItemRole || role == kAXListRole
    }
}
