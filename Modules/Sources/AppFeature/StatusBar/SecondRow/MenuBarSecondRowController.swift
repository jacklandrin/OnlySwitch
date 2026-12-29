import AppKit
import ApplicationServices
import Combine
import Defines
import Dependencies

extension MenuBarRowAX: DependencyKey {
    static let liveValue = Self.live
    static let testValue = Self(discover: { _, _, _ in [] }, activate: { _, _ in .unavailable })
}

@MainActor
final class MenuBarSecondRowController {
    private let client: MenuBarRowAX
    private let previews: MenuBarIconPreviews
    private let session = MenuBarInteractionSession()
    private let coordinator: MenuBarIconHidingCoordinator
    private let provider: HideMenubarIconsSwitch
    private let anchor: () -> NSStatusBarButton?
    private let inventory: MenuBarRowInventory
    private var lastScreen: ScreenSnapshot?
    private var lookup: Task<Void, Never>?
    private var interaction: Task<Void, Never>?
    private var closing: Task<Void, Never>?
    /// Kept after its click ends, so a late popup still isn't an outside click.
    private var tracker: MenuBarPopupTracker?
    /// Replaced clicks of the current reveal whose popup may still be open.
    private var earlier: [MenuBarPopupTracker] = []
    private var lastClick: Click?
    private var openAtMouseDown: Bool?
    private let presenter = MenuBarMenuPresenter()
    private var menuClosedAtMouseDown = false
    /// Whether the current click has asked for a temporary reveal.
    private var revealing = false
    /// A replaced click asked for a reveal that may not have been applied yet.
    private var owesCollapse = false
    private var panel: MenuBarOverflowPanel?
    private var observations = Set<AnyCancellable>()
    private var generation = UUID()
    private(set) var isPanelVisible = false
    /// Refreshes the divider when the applied collapse state, panel visibility or style changes.
    var onDividerChange: (() -> Void)?

    init(
        coordinator: MenuBarIconHidingCoordinator,
        provider: HideMenubarIconsSwitch,
        anchor: @escaping () -> NSStatusBarButton?
    ) {
        @Dependency(MenuBarPreviewClient.self) var previewClient
        previews = MenuBarIconPreviews(client: previewClient)
        @Dependency(MenuBarRowAX.self) var rowClient
        client = rowClient
        inventory = MenuBarRowInventory(client: rowClient)
        self.coordinator = coordinator
        self.provider = provider
        self.anchor = anchor
        coordinator.prepareInventory = { [weak self] allowed in
            guard let self, self.enabled, let button = self.anchor(),
                  let display = self.display, let window = button.window else { return [] }
            self.lastScreen = self.screen
            let generation = self.generation
            let x = window.convertToScreen(button.convert(button.bounds, to: nil)).midX
            let items = await self.client.discover(display, x, allowed)
            guard self.generation == generation, self.display == display, self.enabled else { return [] }
            await self.previews.prepare(items)
            guard self.generation == generation, self.display == display, self.enabled else {
                self.previews.clear()
                return []
            }
            return items
        }
        coordinator.publishInventory = { [weak self] items in
            if items.isEmpty { self?.previews.expansionCleared() }
            self?.inventory.publish(items)
            self?.onDividerChange?()
        }
        NotificationCenter.default.publisher(for: .liveMenuBarIconsChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.previews.clear() }
            .store(in: &observations)
        NotificationCenter.default.publisher(for: .menuBarExpansionStyleChanged)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification))
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.environmentChanged($0.name) }
            .store(in: &observations)
    }

    enum MarkerClick: Equatable { case open, close, ignore, collapse, passThrough }
    enum Dismissal: Equatable { case cancelAll, hideRow }

    static func markerClick(rightClick: Bool, secondRow: Bool, presented: Bool, activating: Bool) -> MarkerClick {
        if rightClick { return activating ? .collapse : .passThrough }
        guard secondRow else { return .passThrough }
        if presented { return .close }
        // The inventory is empty while an earlier click still has the bar revealed.
        return activating ? .ignore : .open
    }

    static func dismissal(revealing: Bool) -> Dismissal {
        revealing ? .hideRow : .cancelAll
    }

    private struct Click: Equatable {
        let item: MenuBarRowItem
        let secondary: Bool
    }

    private struct ScreenSnapshot: Equatable {
        let display: UInt32
        let frame: CGRect
        let scale: CGFloat
    }

    private var display: UInt32? {
        (anchor()?.window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private var screen: ScreenSnapshot? {
        guard let display, let screen = anchor()?.window?.screen else { return nil }
        return ScreenSnapshot(display: display, frame: screen.frame, scale: screen.backingScaleFactor)
    }

    private var enabled: Bool {
        usesSecondRow && AXIsProcessTrusted()
    }

    private var usesSecondRow: Bool {
        Preferences.shared.resolvedMenuBarStyle == .secondRow
    }

    /// Temporary reveals leave the persisted collapse preference unchanged.
    var dividerSymbol: String? {
        Preferences.shared.resolvedMenuBarStyle.dividerSymbol(
            collapsed: coordinator.appliedCollapse == true,
            panelVisible: isPanelVisible,
            revealing: session.isActivating && revealing
        )
    }

    private func setPanelVisible(_ visible: Bool) {
        isPanelVisible = visible
        onDividerChange?()
    }

    func handleClick(collapsed: Bool, rightClick: Bool) -> Bool {
        switch Self.markerClick(
            rightClick: rightClick, secondRow: usesSecondRow,
            presented: session.current != nil, activating: session.isActivating
        ) {
        case .passThrough: return false
        case .collapse: requestVisibility(collapsed: true)
        case .close: dismissRow()
        case .ignore: collapseIfPopupStays()
        case .open: open(collapsed: collapsed)
        }
        return true
    }

    private func open(collapsed: Bool) {
        guard let anchor = anchor() else { return }
        let id = session.begin()
        provider.protectOpenMenu(true)
        let display = self.display
        lookup = Task { [weak self, coordinator, inventory] in
            var hidden: [MenuBarRowItem] = []
            if collapsed, let display {
                hidden = await inventory.hidden(display: display, allowed: coordinator.collapseAllowlist)
            }
            guard let self, self.session.accepts(id) else { return }
            self.lookup = nil
            let panel = self.panel ?? MenuBarOverflowPanel()
            self.panel = panel
            panel.popupContains = { [weak self] in self?.tracker?.contains($0) ?? false }
            panel.rowMouseDown = { [weak self] in
                guard let self else { return }
                self.openAtMouseDown = self.isPopupOpen
                self.menuClosedAtMouseDown = MenuBarRepeatClick.menuJustClosed(
                    closedAt: self.presenter.closedAt, mouseDownAt: .now
                )
            }
            panel.present(
                items: hidden,
                collapsed: collapsed,
                previews: self.previews,
                anchor: anchor,
                select: { [weak self] in self?.activate($0, id: id) },
                showMenu: { [weak self] in self?.activate($0, id: id, secondary: true) },
                expand: { [weak self] in self?.requestVisibility(collapsed: false) },
                dismiss: { [weak self] in self?.dismissRow() }
            )
            self.setPanelVisible(panel.isVisible)
        }
    }

    /// The row is closed but the bar is still revealed. Menus and transient popups close on this
    /// click and the bar collapses by itself; a window that stays would keep it expanded for good.
    private func collapseIfPopupStays() {
        guard let token = session.activation, let tracker else { return }
        closing?.cancel()
        closing = Task { [weak self, session] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard session.acceptsActivation(token), tracker.sample() == true else { return }
            self?.requestVisibility(collapsed: true)
        }
    }

    private var isPopupOpen: Bool {
        guard let tracker else { return false }
        return tracker.sample() == true || tracker.wasOpen(within: .milliseconds(150))
    }

    private func activate(_ item: MenuBarRowItem, id: UUID, secondary: Bool = false) {
        guard session.accepts(id) else { return }
        // System items only offer a press, so a secondary click behaves like a primary one.
        let click = Click(item: item, secondary: secondary && !item.isSystem)
        // A key press has no mouse-down of its own.
        let keyed = NSApp.currentEvent?.type == .keyDown
        let wasOpen = (keyed ? nil : openAtMouseDown) ?? isPopupOpen
        let menuJustClosed = !keyed && menuClosedAtMouseDown
        openAtMouseDown = nil
        menuClosedAtMouseDown = false
        let pending = tracker.map { $0.isPending && (session.isActivating || $0.pressCount > 0) } ?? false
        switch MenuBarRepeatClick.resolve(
            sameTarget: click == lastClick, pending: pending, openAtMouseDown: wasOpen,
            menuJustClosed: menuJustClosed
        ) {
        case .ignore:
            return
        case .closePopup:
            // The original click keeps watching, and collapses once the popup is gone.
            guard let tracker else { return }
            closing?.cancel()
            closing = Task { [client] in await client.closePopup(item, tracker) }
            return
        case .activate:
            break
        }
        guard display == item.display else {
            dismissRow()
            return
        }
        // A replaced click may have left the bar revealed, unless it had just collapsed it again.
        owesCollapse = session.isActivating && (revealing || owesCollapse)
        revealing = session.isActivating && revealing && coordinator.appliedCollapse != true
        guard let token = session.startActivation(id) else { return }
        interaction?.cancel()
        closing?.cancel()
        presenter.cancel()
        tracker?.abandon()
        // Popups opened over a collapsed bar don't depend on this click's reveal.
        earlier = revealing ? (earlier + [tracker].compactMap { $0 }).filter(\.mayBeOpen) : []
        let earlier = earlier
        let owners = item.isSystem
            ? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter")
                .map(\.processIdentifier)
            : [item.pid]
        let next = MenuBarPopupTracker(
            owners: Set(owners), menuBars: MenuBarPopupTracker.menuBars(),
            windows: MenuBarPopupTracker.onScreenWindows
        )
        tracker = next
        lastClick = click
        let context = MenuBarActivationContext(tracker: next, anchor: panel?.popupAnchor(for: item))
        let runner = MenuBarActivationRunner(
            coordinator: coordinator,
            session: session,
            client: client,
            display: { [weak self] in self?.display },
            willReveal: { [weak self] in
                self?.revealing = true
                self?.previews.hold()
                self?.onDividerChange?()
            },
            leaveExpanded: { [provider] in await provider.keepExpandedForManualInteraction() },
            previousPopupOpen: { earlier.contains { $0.sample() == true } },
            presentMenu: { [presenter] in await presenter.present($0, anchor: $1) }
        )
        interaction = Task { [weak self, session] in
            let ending = await runner.run(item, secondary: click.secondary, token: token, context: context)
            guard let self, let ending, session.acceptsActivation(token) else { return }
            switch ending {
            case .kept:
                session.endActivation(token)
                self.revealing = false
                self.owesCollapse = false
                self.onDividerChange?()
                if session.current == nil {
                    self.tearDown()
                    self.provider.protectOpenMenu(false)
                }
            case .leftExpanded:
                // The provider now decides about menu protection.
                self.tearDown()
            }
        }
    }

    /// The user closed the row. A click that revealed the bar still has to collapse it again.
    private func dismissRow() {
        guard session.current != nil else { return }
        switch Self.dismissal(revealing: session.isActivating && (revealing || owesCollapse)) {
        case .cancelAll:
            cancel()
        case .hideRow:
            session.endPresentation()
            // Nothing is pressed once the row is gone.
            tracker?.abandon()
            closing?.cancel()
            presenter.cancel()
            panel?.close()
            setPanelVisible(false)
        }
    }

    private func environmentChanged(_ name: Notification.Name) {
        // A Space switch only dismisses the panel: the inventory cannot be collected again
        // until the next collapse, so it must survive.
        if name == .menuBarExpansionStyleChanged {
            generation = UUID()
            inventory.publish([])
            previews.clear()
        } else if name == NSApplication.didChangeScreenParametersNotification, screenChanged() {
            // Items stay: each open revalidates them by display and process.
            generation = UUID()
            previews.clear()
        }
        let wasTemporarilyExpanded = session.activation != nil && coordinator.appliedCollapse == false
        cancel()
        if wasTemporarilyExpanded {
            Task { [provider] in await provider.keepExpandedForManualInteraction() }
        }
        onDividerChange?()
    }

    private func screenChanged() -> Bool {
        // The notification also fires when nothing about the anchor's screen changed.
        guard let screen else { return false }
        defer { lastScreen = screen }
        return lastScreen != nil && lastScreen != screen
    }

    private func requestVisibility(collapsed: Bool) {
        cancel()
        Task { [provider] in try? await provider.operateSwitch(isOn: collapsed) }
    }

    /// Ends the row and any click, for visibility changes made elsewhere.
    func cancel() {
        guard session.current != nil || session.activation != nil else { return }
        tearDown()
        provider.protectOpenMenu(false)
    }

    private func tearDown() {
        presenter.cancel()
        tracker?.abandon()
        session.invalidate()
        lookup?.cancel()
        interaction?.cancel()
        closing?.cancel()
        lookup = nil
        interaction = nil
        closing = nil
        tracker = nil
        earlier = []
        lastClick = nil
        openAtMouseDown = nil
        menuClosedAtMouseDown = false
        revealing = false
        owesCollapse = false
        panel?.close()
        setPanelVisible(false)
    }

    isolated deinit { cancel() }
}

extension StatusBarController {
    static func secondRowClick(secondRow: Bool, rightClick: Bool) -> Bool {
        secondRow && !rightClick
    }
}
