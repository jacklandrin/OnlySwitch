import AppKit
import os

/// Core Graphics coordinates. Window names and images are never read.
struct MenuBarPopupWindow: Equatable, Sendable {
    let id: CGWindowID
    let pid: pid_t
    let layer: Int
    let frame: CGRect
}

struct MenuBarActivationContext: Sendable {
    let tracker: MenuBarPopupTracker
    let anchor: MenuBarPopupPlacement.Anchor?
}

/// Attributes to one press the windows its owner put on screen afterwards.
/// Read synchronously by the click monitors and by the AX reader.
final class MenuBarPopupTracker: Sendable {
    private struct State: Sendable {
        /// Nil until a press, and when the window list couldn't be read.
        var baseline: Set<CGWindowID>?
        var approved = Set<CGWindowID>()
        var pressedAt: ContinuousClock.Instant?
        var pressCount = 0
        /// The last sample that saw a popup.
        var recent: (at: ContinuousClock.Instant, windows: [MenuBarPopupWindow])?
        /// The first later sample that saw none.
        var closedAt: ContinuousClock.Instant?
        var abandoned = false
        var refused = false
    }

    let owners: Set<pid_t>
    private let menuBars: [CGRect]
    private let windows: @Sendable () -> [MenuBarPopupWindow]?
    private let now: @Sendable () -> ContinuousClock.Instant
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(
        owners: Set<pid_t>, menuBars: [CGRect],
        windows: @escaping @Sendable () -> [MenuBarPopupWindow]?,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
        self.owners = owners
        self.menuBars = menuBars
        self.windows = windows
        self.now = now
    }

    /// Takes a new baseline, unless the press has been withdrawn.
    func beginPress() -> Bool {
        state.withLock { state in
            guard !state.abandoned else {
                state.refused = true
                return false
            }
            state.baseline = windows().map { Set($0.map(\.id)) }
            state.approved = []
            state.recent = nil
            state.closedAt = nil
            state.pressedAt = now()
            state.pressCount += 1
            return true
        }
    }

    /// Whether a popup is on screen now; nil when unknown.
    func sample() -> Bool? {
        state.withLock { state in
            guard let popups = popups(in: state) else { return nil }
            if !popups.isEmpty {
                state.recent = (now(), popups)
                state.closedAt = nil
            } else if state.recent != nil, state.closedAt == nil {
                state.closedAt = now()
            }
            return !popups.isEmpty
        }
    }

    /// New windows of the owners, including ordinary ones that haven't been approved.
    func candidates() -> [MenuBarPopupWindow] {
        state.withLock { newWindows(in: $0) ?? [] }
    }

    func approve(_ id: CGWindowID) {
        state.withLock { _ = $0.approved.insert(id) }
    }

    /// Includes a popup that the click itself has just closed.
    func contains(_ point: CGPoint) -> Bool {
        // A menu's shadow margin reaches over the menu bar, where clicks belong to other items.
        guard !menuBars.contains(where: { $0.contains(point) }) else { return false }
        return state.withLock { state in
            var found = popups(in: state) ?? []
            if let recent = state.recent, justOpen(state, within: .milliseconds(150)) {
                found += recent.windows
            }
            return found.contains { $0.frame.contains(point) }
        }
    }

    func wasOpen(within duration: Duration) -> Bool {
        state.withLock { justOpen($0, within: duration) }
    }

    /// The bar must not collapse while an earlier click's popup is open or about to open.
    var mayBeOpen: Bool { pressCount > 0 && (isPending || sample() == true) }

    func abandon() {
        state.withLock { $0.abandoned = true }
    }

    var isAbandoned: Bool { state.withLock { $0.abandoned } }
    var refusedPress: Bool { state.withLock { $0.refused } }
    var pressCount: Int { state.withLock { $0.pressCount } }

    /// Not pressed yet, or pressed less than 500 ms ago without a popup.
    var isPending: Bool {
        state.withLock { state in
            guard let pressedAt = state.pressedAt else { return true }
            return state.recent == nil && now() - pressedAt < .milliseconds(500)
        }
    }

    /// Counts from the sample that saw the popup closed, because polling slows down to 200 ms
    /// plus the AX reads. An older open sample says nothing once nobody polls any more.
    private func justOpen(_ state: State, within duration: Duration) -> Bool {
        guard let recent = state.recent else { return false }
        let end = state.closedAt ?? now()
        return end - recent.at <= .milliseconds(500) && now() - end <= duration
    }

    private func newWindows(in state: State) -> [MenuBarPopupWindow]? {
        guard let baseline = state.baseline, let list = windows() else { return nil }
        return list.filter { window in
            owners.contains(window.pid) && !baseline.contains(window.id) &&
                !menuBars.contains { $0.contains(window.frame) }
        }
    }

    private func popups(in state: State) -> [MenuBarPopupWindow]? {
        newWindows(in: state)?.filter { $0.layer != 0 || state.approved.contains($0.id) }
    }
}

extension MenuBarPopupTracker {
    static let onScreenWindows: @Sendable () -> [MenuBarPopupWindow]? = {
        guard let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return MenuBarPopupWindow(id: id, pid: pid, layer: layer, frame: frame)
        }
    }

    /// Status items appear inside these areas and are never popups.
    @MainActor static func menuBars() -> [CGRect] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            var bounds = CGDisplayBounds(number.uint32Value)
            bounds.size.height = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
            return bounds
        }
    }
}

/// A popup is closed only when every signal that saw it open says so.
struct MenuBarPopupLifecycle {
    private var axOpened = false
    private var popupOpened = false

    var opened: Bool { axOpened || popupOpened }

    mutating func finished(ax: Bool?, popup: Bool?) -> Bool {
        if ax == true { axOpened = true }
        if popup == true { popupOpened = true }
        return opened && (!axOpened || ax == false) && (!popupOpened || popup == false)
    }
}

enum MenuBarRepeatClick: Equatable {
    case activate, ignore, closePopup

    static func resolve(
        sameTarget: Bool, pending: Bool, openAtMouseDown: Bool, menuJustClosed: Bool = false
    ) -> Self {
        guard sameTarget else { return .activate }
        // The click that closed a rebuilt menu must not reopen it.
        if menuJustClosed || pending { return .ignore }
        return openAtMouseDown ? .closePopup : .activate
    }

    static func menuJustClosed(closedAt: ContinuousClock.Instant?, mouseDownAt: ContinuousClock.Instant) -> Bool {
        guard let closedAt else { return false }
        return mouseDownAt - closedAt <= .milliseconds(150)
    }
}
