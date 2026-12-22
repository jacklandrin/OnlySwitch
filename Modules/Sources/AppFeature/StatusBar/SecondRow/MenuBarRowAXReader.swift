import AppKit
import ApplicationServices

/// AX objects stay inside this actor. A timeout is set on each individual
/// element because AX messaging timeouts do not propagate to descendants.
actor MenuBarRowAXReader {
    private struct Extra {
        let key: String
        let element: AXUIElement
        let frame: CGRect
        let isOnlyExtra: Bool
        var name: String? = nil
    }

    // Some applications expose a single unnamed extra. Retain its identity only
    // inside this actor, and never press it unless a new AX lookup agrees.
    private var unnamed: [Int32: AXUIElement] = [:]
    private var deadline = ContinuousClock.now

    func discover(
        _ applications: [MenuBarRowProcess], system: MenuBarRowProcess? = nil,
        display: UInt32, markerX: CGFloat, allowed: Set<String>?
    ) -> [MenuBarRowItem] {
        // Keep identities of live processes this pass may not reach before its deadline.
        unnamed = unnamed.filter { NSRunningApplication(processIdentifier: $0.key)?.isTerminated == false }
        guard CGDisplayIsOnline(display) != 0, let own = Bundle.main.bundleIdentifier else { return [] }
        deadline = .now + .milliseconds(850)
        let bounds = CGDisplayBounds(display)
        var records = [(MenuBarRowItem, CGFloat)]()
        // Collected first so slow apps can't use up the deadline before the system items.
        if let system {
            // Unlike app icons, these can't be collected later, so one failed read is worth a retry.
            let extras = systemExtras(display: display) ?? systemExtras(display: display) ?? []
            let groups = Dictionary(grouping: extras, by: \.key)
            for extra in extras where groups[extra.key]?.count == 1 && onDisplay(extra.frame, bounds) {
                let item = MenuBarRowItem(
                    bundle: system.bundle, key: extra.key, pid: system.pid, name: extra.name ?? system.name,
                    display: display, launched: system.launched, captureFrame: extra.frame
                )
                records.append((item, extra.frame.midX))
            }
        }
        for app in applications {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { break }
            let extras = extras(pid: app.pid, recording: true)
            let groups = Dictionary(grouping: extras, by: \.key)
            for extra in extras where groups[extra.key]?.count == 1 && onDisplay(extra.frame, bounds) {
                guard !supportedActions(extra.element).isEmpty else { continue }
                let item = MenuBarRowItem(
                    bundle: app.bundle, key: extra.key, pid: app.pid, name: app.name,
                    display: display, launched: app.launched, captureFrame: extra.frame,
                    isOnlyExtra: extra.isOnlyExtra
                )
                records.append((item, extra.frame.midX))
            }
        }
        guard !Task.isCancelled else { return [] }
        return MenuBarRowAX.select(records, markerX: markerX, own: own, allowed: allowed)
    }

    func hiddenBySpacer(_ items: [MenuBarRowItem]) -> [MenuBarRowItem] {
        deadline = .now + .milliseconds(700)
        return items.filter { item in
            guard available(item), let match = unique(item) else { return false }
            return match.frame.maxX <= CGDisplayBounds(item.display).minX
        }
    }

    /// Read the actual menu bar, not our own AXExtrasMenuBar. AppKit continues
    /// reporting the original frames even when MenuBarAgent has hidden them.
    func currentProcessControlsVisible(
        markerX: CGFloat, mainX: CGFloat, bounds: CGRect, tolerance: CGFloat
    ) -> Bool {
        deadline = .now + .milliseconds(350)
        guard mainX - markerX > 2 * tolerance, AXIsProcessTrusted(),
              let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first
        else { return false }

        let application = AXUIElementCreateApplication(agent.processIdentifier)
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let windows: [AXUIElement] = read(application, kAXWindowsAttribute),
              let window = windows.first(where: { frame($0)?.intersects(bounds) == true }),
              let groups: [AXUIElement] = read(window, kAXChildrenAttribute)
        else { return false }
        var marker = false
        var main = false
        for group in groups {
            guard let frame = frame(group), frame.intersects(bounds) else { continue }
            let atMarker = abs(frame.midX - markerX) <= tolerance
            let atMain = abs(frame.midX - mainX) <= tolerance
            guard atMarker || atMain else { continue }
            let children: [AXUIElement] = read(group, kAXChildrenAttribute) ?? []
            guard ([group] + children).contains(where: { element in
                var owner: pid_t = 0
                return AXUIElementGetPid(element, &owner) == .success && owner == pid
            }) else { continue }
            marker = marker || atMarker
            main = main || atMain
            if marker && main { return true }
        }
        return false
    }

    func hiddenByAssertion(_ items: [MenuBarRowItem], display: UInt32) -> [MenuBarRowItem] {
        deadline = .now + .milliseconds(750)
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
            .first?.processIdentifier else { return [] }
        let agent = AXUIElementCreateApplication(pid)
        let bounds = CGDisplayBounds(display)
        guard let windows: [AXUIElement] = read(agent, kAXWindowsAttribute),
              let window = windows.first(where: { frame($0)?.intersects(bounds) == true }),
              let children: [AXUIElement] = read(window, kAXChildrenAttribute) else { return [] }
        var visible = Set<Int32>()
        for group in children {
            guard let role: String = read(group, kAXRoleAttribute) else { return [] }
            guard role == kAXGroupRole as String else { continue }
            guard let nodes: [AXUIElement] = read(group, kAXChildrenAttribute) else { return [] }
            for node in [group] + nodes {
                var owner: pid_t = 0
                guard AXUIElementGetPid(node, &owner) == .success else { return [] }
                visible.insert(owner)
            }
        }
        guard visible.contains(ProcessInfo.processInfo.processIdentifier) else { return [] }
        // The agent owns nodes of its own, so system items are told apart by key.
        var visibleKeys = Set<String>()
        if items.contains(where: \.isSystem) {
            // They were hidden when collected; a failed read must not empty the apps' list too.
            visibleKeys = Set((systemExtras(display: display) ?? []).map(\.key))
        }
        return items.filter { item in
            let shown = item.isSystem ? visibleKeys.contains(item.key) : visible.contains(item.pid)
            return item.display == display && !shown && available(item)
        }
    }

    func activate(_ item: MenuBarRowItem, action: MenuBarRowAX.ItemAction) async -> MenuBarRowAX.ActivationResult {
        let limit = ContinuousClock.now + .seconds(1)
        var layout = MenuBarRowAX.Layout()
        while ContinuousClock.now < limit && available(item) {
            deadline = limit
            let sample = target(item)
            if layout.ready(sample?.frame) {
                let matches = matches(item)
                guard let element = matches.first?.element else { return .unavailable }
                var failure = MenuBarRowAX.ActivationResult.unavailable
                let shouldObserve = layout.pressOnce(matching: matches.map(\.frame)) {
                    guard let menuOpen = menuState(element, item: item) else { return false }
                    guard !menuOpen else {
                        failure = .unconfirmed
                        return false
                    }
                    guard supportedActions(element).contains(action), ContinuousClock.now < limit,
                          available(item) else { return false }
                    let result = AXUIElementPerformAction(element, action.name as CFString)
                    if let error = MenuBarRowAX.MenuLifecycle.pressFailure(after: result) {
                        failure = error
                        return false
                    }
                    return true
                }
                guard shouldObserve else { return available(item) ? failure : .unconfirmed }
                return await waitForMenu(element, item: item) ? .finished : .unconfirmed
            }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return .unconfirmed }
        }
        return available(item) ? .unavailable : .unconfirmed
    }

    private func waitForMenu(_ element: AXUIElement, item: MenuBarRowItem) async -> Bool {
        var lifecycle = MenuBarRowAX.MenuLifecycle()
        let start = ContinuousClock.now
        while available(item) {
            deadline = start + (lifecycle.opened ? .seconds(60) : .seconds(1))
            guard ContinuousClock.now < deadline else { return false }
            if let open = menuState(element, item: item), lifecycle.finished(open: open) { return available(item) }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
        }
        return false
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
        guard !owners.isEmpty,
              let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        return windows.contains { window in
            guard window[kCGWindowLayer as String] as? Int == 101,
                  let owner = window[kCGWindowOwnerPID as String] as? pid_t else { return false }
            return owners.contains(owner)
        }
    }

    private func hasMenuChild(_ element: AXUIElement) -> Bool? {
        guard let children: [AXUIElement] = read(element, kAXChildrenAttribute) else { return nil }
        for child in children {
            guard let role: String = read(child, kAXRoleAttribute) else { return nil }
            if role == kAXMenuRole as String { return true }
        }
        return false
    }

    private func available(_ item: MenuBarRowItem) -> Bool {
        !Task.isCancelled && AXIsProcessTrusted() && CGDisplayIsActive(item.display) != 0 &&
        MenuBarRowProcess.valid(item)
    }

    private func target(_ item: MenuBarRowItem) -> Extra? {
        guard let extra = unique(item), onDisplay(extra.frame, CGDisplayBounds(item.display)) else { return nil }
        return extra
    }

    private func onDisplay(_ rect: CGRect, _ bounds: CGRect) -> Bool {
        bounds.contains(CGPoint(x: rect.midX, y: rect.midY))
    }

    private func unique(_ item: MenuBarRowItem) -> Extra? {
        let matches = matches(item)
        return matches.count == 1 ? matches.first : nil
    }

    private func matches(_ item: MenuBarRowItem) -> [Extra] {
        let candidates = item.isSystem ? systemExtras(display: item.display) ?? [] : extras(pid: item.pid)
        return candidates.filter { $0.key == item.key }
    }

    /// Nil when the tree can't be read, so callers don't mistake a failed read for hidden items.
    private func systemExtras(display: UInt32) -> [Extra]? {
        guard #available(macOS 27, *),
              let pid = NSRunningApplication
                .runningApplications(withBundleIdentifier: MenuBarSystemItem.agentBundle).first?.processIdentifier
        else { return nil }
        let bounds = CGDisplayBounds(display)
        // One window per Space, all with the same bounds.
        guard let windows: [AXUIElement] = read(AXUIElementCreateApplication(pid), kAXWindowsAttribute),
              let window = windows.first(where: { frame($0)?.intersects(bounds) == true }) else { return nil }
        var result = [Extra]()
        // Window, group, hosting view, item. Nodes owned by other apps are never descended into.
        func collect(_ element: AXUIElement, depth: Int) -> Bool {
            guard let children: [AXUIElement] = read(element, kAXChildrenAttribute) else { return false }
            for child in children {
                var owner: pid_t = 0
                guard AXUIElementGetPid(child, &owner) == .success else { return false }
                guard owner == pid else { continue }
                guard let role: String = read(child, kAXRoleAttribute) else { return false }
                if role == kAXGroupRole as String, depth < 2 {
                    guard collect(child, depth: depth + 1) else { return false }
                } else if role == kAXMenuBarItemRole as String {
                    guard append(child) else { return false }
                }
            }
            return true
        }
        func append(_ element: AXUIElement) -> Bool {
            var value: CFTypeRef?
            guard ContinuousClock.now < deadline, !Task.isCancelled,
                  AXUIElementSetMessagingTimeout(element, 0.1) == .success else { return false }
            let status = AXUIElementCopyAttributeValue(element, kAXIdentifierAttribute as CFString, &value)
            // Having no identifier is normal; any other error would make a shown item look hidden.
            if status == .noValue || status == .attributeUnsupported { return true }
            guard status == .success else { return false }
            guard let key = MenuBarSystemItem.key(identifier: value as? String) else { return true }
            guard let rect = frame(element) else { return false }
            let name = MenuBarSystemItem.name(description: read(element, kAXDescriptionAttribute), key: key)
            result.append(Extra(key: key, element: element, frame: rect, isOnlyExtra: false, name: name))
            return true
        }
        return collect(window, depth: 0) ? result : nil
    }

    private func extras(pid: Int32, recording: Bool = false) -> [Extra] {
        let application = AXUIElementCreateApplication(pid)
        guard let bar: AXUIElement = read(application, kAXExtrasMenuBarAttribute),
              let children: [AXUIElement] = read(bar, kAXChildrenAttribute) else { return [] }
        var result = [Extra]()
        for child in children {
            guard let role: String = read(child, kAXRoleAttribute) else { return [] }
            guard role == kAXMenuBarItemRole as String else { continue }
            var owner: pid_t = 0
            guard AXUIElementGetPid(child, &owner) == .success, owner == pid,
                  let rect = frame(child) else { return [] }
            let key: String
            if let identifier: String = read(child, kAXIdentifierAttribute), !identifier.isEmpty {
                key = "id:" + identifier
            } else if let title: String = read(child, kAXTitleAttribute), !title.isEmpty {
                key = "title:" + title
            } else if let description: String = read(child, kAXDescriptionAttribute), !description.isEmpty {
                key = "description:" + description
            } else if children.count == 1 {
                if recording {
                    unnamed[pid] = child
                } else {
                    guard let original = unnamed[pid], CFEqual(original, child) else { continue }
                }
                key = "single"
            } else {
                continue
            }
            result.append(Extra(key: key, element: child, frame: rect, isOnlyExtra: children.count == 1))
        }
        return result
    }

    private func supportedActions(_ element: AXUIElement) -> [MenuBarRowAX.ItemAction] {
        var actions: CFArray?
        guard ContinuousClock.now < deadline, !Task.isCancelled,
              AXUIElementCopyActionNames(element, &actions) == .success,
              let names = actions as? [String] else { return [] }
        return MenuBarRowAX.ItemAction.allCases.filter { names.contains($0.name) }
    }

    private func frame(_ element: AXUIElement) -> CGRect? {
        guard let origin: AXValue = read(element, kAXPositionAttribute),
              let size: AXValue = read(element, kAXSizeAttribute),
              AXValueGetType(origin) == .cgPoint, AXValueGetType(size) == .cgSize else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(origin, .cgPoint, &point), AXValueGetValue(size, .cgSize, &dimensions),
              point.x.isFinite, point.y.isFinite, dimensions.width.isFinite, dimensions.height.isFinite,
              dimensions.width > 0, dimensions.height > 0 else { return nil }
        return CGRect(origin: point, size: dimensions)
    }

    private func read<Value>(_ element: AXUIElement, _ attribute: String) -> Value? {
        var value: CFTypeRef?
        guard ContinuousClock.now < deadline, !Task.isCancelled,
              AXUIElementSetMessagingTimeout(element, 0.1) == .success,
              AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? Value
    }
}
