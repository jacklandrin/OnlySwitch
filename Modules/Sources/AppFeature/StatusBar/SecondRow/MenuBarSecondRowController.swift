import AppKit
import ApplicationServices
import Combine
import Defines
import Dependencies

extension MenuBarRowAX: DependencyKey {
    static let liveValue = Self.live
    static let testValue = Self(discover: { _, _, _ in [] }, activate: { _ in .unavailable })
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
    private var interaction: Task<Void, Never>?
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
            if items.isEmpty { self?.previews.clear() }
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
            panelVisible: isPanelVisible
        )
    }

    private func setPanelVisible(_ visible: Bool) {
        isPanelVisible = visible
        onDividerChange?()
    }

    func handleClick(collapsed: Bool, rightClick: Bool) -> Bool {
        if rightClick, session.isActivating {
            requestVisibility(collapsed: true)
            return true
        }
        guard StatusBarController.secondRowClick(secondRow: usesSecondRow, rightClick: rightClick) else {
            return false
        }
        // The panel has already closed while the selected native menu is in use.
        guard !session.isActivating else { return true }
        if session.current != nil {
            cancel()
            return true
        }
        guard let anchor = anchor() else { return true }
        let id = session.begin()
        provider.protectOpenMenu(true)
        let display = self.display
        interaction = Task { [weak self, coordinator, inventory] in
            var hidden: [MenuBarRowItem] = []
            if collapsed, let display {
                hidden = await inventory.hidden(display: display, allowed: coordinator.collapseAllowlist)
            }
            guard let self, self.session.accepts(id) else { return }
            self.interaction = nil
            let panel = self.panel ?? MenuBarOverflowPanel()
            self.panel = panel
            panel.present(
                items: hidden,
                collapsed: collapsed,
                previews: self.previews,
                anchor: anchor,
                select: { [weak self] in self?.activate($0, id: id) },
                showMenu: { [weak self] in self?.activate($0, id: id, secondary: true) },
                expand: { [weak self] in self?.requestVisibility(collapsed: false) },
                dismiss: { [weak self] in self?.cancel() }
            )
            self.setPanelVisible(panel.isVisible)
        }
        return true
    }

    private func activate(_ item: MenuBarRowItem, id: UUID, secondary: Bool = false) {
        guard session.startActivation(id) else { return }
        setPanelVisible(false)
        // System items only offer a press, so a secondary click behaves like a primary one.
        let secondary = secondary && !item.isSystem
        interaction = Task { [weak self, coordinator, session, client] in
            let perform = secondary ? client.showMenu : client.activate
            do {
                guard session.accepts(id), self?.display == item.display else {
                    if session.accepts(id) { self?.cancel() }
                    return
                }
                // Hidden system items are absent from the AX tree until revealed.
                if !item.isSystem, coordinator.backend == .nativeVisibilityAssertion,
                   coordinator.appliedCollapse == true {
                    let result = await perform(item)
                    guard session.accepts(id) else { return }
                    guard !secondary, result.requiresReveal else {
                        self?.cancel()
                        return
                    }
                    guard self?.display == item.display else {
                        self?.cancel()
                        return
                    }
                }
                try await coordinator.temporary(false, id: id, session: session)
                guard session.accepts(id) else { return }
                guard self?.display == item.display else {
                    await self?.leaveExpanded(id)
                    return
                }
                let result = await perform(item)
                // An unavailable system item was removed while hidden; collapsing again refreshes the list.
                guard result == .finished || ((secondary || item.isSystem) && result == .unavailable) else {
                    await self?.leaveExpanded(id)
                    return
                }
                try await coordinator.temporary(true, id: id, session: session)
                guard session.accepts(id) else { return }
                self?.cancel()
            } catch {
                await self?.leaveExpanded(id)
            }
        }
    }

    private func leaveExpanded(_ id: UUID) async {
        guard session.accepts(id) else { return }
        // Never time out and hide a menu whose close could not be verified.
        await provider.keepExpandedForManualInteraction()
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
        let wasTemporarilyExpanded = session.isActivating && coordinator.appliedCollapse == false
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

    func cancel() {
        guard session.current != nil else { return }
        session.invalidate()
        interaction?.cancel()
        interaction = nil
        panel?.close()
        provider.protectOpenMenu(false)
        setPanelVisible(false)
    }

    isolated deinit { cancel() }
}

extension StatusBarController {
    static func secondRowClick(secondRow: Bool, rightClick: Bool) -> Bool {
        secondRow && !rightClick
    }
}
