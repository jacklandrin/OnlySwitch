import AppKit
import ScreenGuide

enum ScreenGuideWindows {
    struct Window: Equatable { var id: CGWindowID; var frame: CGRect }

    /// Call before showing any panel. Without a usable window, only the whole display can be captured.
    @MainActor static func currentContext() -> ScreenGuideContext {
        let app = NSWorkspace.shared.frontmostApplication
        let isOwnApp = app?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        let pid = app?.processIdentifier ?? 0
        let window = isOwnApp ? nil : frontWindow(pid: pid, in: onScreenWindows())
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        var display = screen?.displayID ?? CGMainDisplayID()
        if let window {
            var count: UInt32 = 0
            var match: CGDirectDisplayID = 0
            let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
            if CGGetDisplaysWithPoint(center, 1, &match, &count) == .success, count > 0 { display = match }
        }
        return ScreenGuideContext(
            pid: isOwnApp ? 0 : pid, appName: isOwnApp ? "" : app?.localizedName ?? "",
            windowID: window?.id, displayID: display, bundleID: isOwnApp ? nil : app?.bundleIdentifier
        )
    }

    static func frame(of id: CGWindowID) -> CGRect? {
        onScreenWindows().first { ($0[kCGWindowNumber as String] as? Int) == Int(id) }.flatMap(bounds)
    }

    /// The window's frame while its app, or this one, is in front. Another app may cover it.
    @MainActor static func frontFrame(of id: CGWindowID) -> CGRect? {
        frontFrame(
            of: id, frontmost: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            own: ProcessInfo.processInfo.processIdentifier, in: onScreenWindows()
        )
    }

    static func frontFrame(of id: CGWindowID, frontmost: pid_t?, own: pid_t, in windows: [[String: Any]]) -> CGRect? {
        guard let info = windows.first(where: { $0[kCGWindowNumber as String] as? Int == Int(id) }),
              let owner = info[kCGWindowOwnerPID as String] as? Int,
              let frontmost, [owner, Int(own)].contains(Int(frontmost)) else { return nil }
        return bounds(info)
    }

    /// The app's normal windows, front to back.
    static func all(of pid: pid_t) -> [Window] { normalWindows(pid: pid, in: onScreenWindows()) }

    /// The list is ordered front to back.
    static func frontWindow(pid: pid_t, in windows: [[String: Any]]) -> Window? { normalWindows(pid: pid, in: windows).first }

    static func normalWindows(pid: pid_t, in windows: [[String: Any]]) -> [Window] {
        windows.compactMap { info in
            guard info[kCGWindowOwnerPID as String] as? Int == Int(pid),
                  info[kCGWindowLayer as String] as? Int == 0,
                  info[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let id = info[kCGWindowNumber as String] as? Int,
                  let frame = bounds(info), frame.width >= 50, frame.height >= 50 else { return nil }
            return Window(id: CGWindowID(id), frame: frame)
        }
    }

    /// Pull-down, pop-up and context menus the app has open. They have a window level of their own.
    static func openMenus(of pid: pid_t) -> Int { openMenus(of: pid, in: onScreenWindows()) }

    static func openMenus(of pid: pid_t, in windows: [[String: Any]]) -> Int {
        windows.count {
            $0[kCGWindowOwnerPID as String] as? Int == Int(pid)
                && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow))
        }
    }

    /// Which process has the topmost window at each place. OnlySwitch's own windows count unless they let the mouse through:
    /// a click there would never reach the app.
    @MainActor static func owners(at places: [CGPoint]) -> [pid_t?] {
        let passing = Set(NSApp.windows.filter(\.ignoresMouseEvents).map { CGWindowID(clamping: $0.windowNumber) })
        let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let free = NSScreen.screens.map(\.visibleFrame).map { frame in
            CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
        }
        return owners(at: places, passing: passing, dock: dock, free: free, displays: displays(), in: onScreenWindows())
    }

    /// `free` are the parts of the displays beside the menu bar and the Dock. The Dock's own window can cover a whole display
    /// and lets the mouse through everywhere but on the Dock itself.
    static func owners(
        at places: [CGPoint], passing: Set<CGWindowID>, dock: pid_t? = nil, free: [CGRect] = [], displays: [CGRect] = [],
        in windows: [[String: Any]]
    ) -> [pid_t?] {
        let solid = windows.compactMap { info -> (pid: pid_t, frame: CGRect, isBackdrop: Bool)? in
            guard info[kCGWindowAlpha as String] as? Double ?? 1 > 0, let frame = bounds(info),
                  let pid = info[kCGWindowOwnerPID as String] as? Int, let id = info[kCGWindowNumber as String] as? Int,
                  !passing.contains(CGWindowID(clamping: id)), !isCursor(info) else { return nil }
            let isBackdrop = dock == pid_t(pid) && info[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.dockWindow))
                && displays.contains { frame.contains($0) }
            return (pid_t(pid), frame, isBackdrop)
        }
        return places.map { place in
            let isFree = free.contains { $0.contains(place) }
            return solid.first { $0.frame.contains(place) && !($0.isBackdrop && isFree) }?.pid
        }
    }

    /// The system draws the pointer itself in a window above everything, which is always at the place.
    private static func isCursor(_ info: [String: Any]) -> Bool {
        info[kCGWindowLayer as String] as? Int ?? 0 >= Int(CGWindowLevelForKey(.cursorWindow))
            && info[kCGWindowOwnerName as String] as? String == "Window Server"
    }

    /// Outside of these the system would hold the pointer at an edge.
    static func displays() -> [CGRect] {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map(CGDisplayBounds)
    }

    private static func onScreenWindows() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    private static func bounds(_ info: [String: Any]) -> CGRect? {
        (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }
}
