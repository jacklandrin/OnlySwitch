import AppKit
import Combine
import ComposableArchitecture
import SwiftUI

@MainActor
final class MenuBarOverflowPanel {
    private let window = MenuBarRowWindow(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: true
    )
    private let store = Store(initialState: MenuBarOverflowFeature.State()) {
        MenuBarOverflowFeature()
    }
    private var monitors: [Any] = []
    private var observations = Set<AnyCancellable>()
    private var activePreviews: MenuBarIconPreviews?

    private let iconViews = MenuBarIconViews()

    /// Whether a point, in Core Graphics coordinates, belongs to the clicked item's popup.
    var popupContains: (@MainActor (CGPoint) -> Bool)?
    var rowMouseDown: (@MainActor () -> Void)?

    var isVisible: Bool { window.isVisible }

    private var isPresented: Bool { store.presented }

    init() {
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .popUpMenu
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.animationBehavior = .none
    }

    isolated deinit {
        hideWindow()
    }

    func present(
        items: [MenuBarRowItem],
        collapsed: Bool,
        previews: MenuBarIconPreviews,
        anchor: NSStatusBarButton,
        select: @escaping @MainActor (MenuBarRowItem) -> Void,
        showMenu: @escaping @MainActor (MenuBarRowItem) -> Void,
        expand: @escaping @MainActor () -> Void,
        dismiss: @escaping @MainActor () -> Void
    ) {
        close()
        guard let source = anchor.window, let visible = source.screen?.visibleFrame else {
            dismiss()
            return
        }

        let session = UUID()
        store.send(.open(session, items, saved: Preferences.shared.menuBarSecondRowOrder))
        let send: @MainActor (MenuBarOverflowFeature.Action) -> Void = { [weak self] action in
            guard let self, self.store.session == session, self.isPresented else { return }
            let previousOrder = self.store.savedOrder
            self.store.send(action)
            if self.store.savedOrder != previousOrder {
                Preferences.shared.menuBarSecondRowOrder = self.store.savedOrder
            }
            guard let outcome = self.store.outcome else {
                // Only the tools take focus back; a finished click must not steal it from a new window.
                switch action {
                case .beginEditing, .finishEditing, .move, .resetLayout: self.window.allowKey()
                default: break
                }
                return
            }
            // Relinquish key focus before the controller attempts a native menu press.
            if outcome.isFinal {
                self.hideWindow()
            } else {
                self.window.yieldKey()
            }
            switch outcome {
            case let .selected(item): select(item)
            case let .menuRequested(item): showMenu(item)
            case .expanded: expand()
            case .dismissed: dismiss()
            }
        }

        let marker = source.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let artwork = icons(for: items)
        let symbols = systemSymbols(for: items)
        let view = MenuBarOverflowView(
            store: store, collapsed: collapsed, previews: previews,
            icons: artwork, systemSymbols: symbols, maximumWidth: visible.width,
            resize: { [weak self] width in
                guard let self, self.store.session == session, self.isPresented,
                      self.window.isVisible, self.window.frame.width != width else { return }
                let size = NSSize(width: width, height: self.window.frame.height)
                self.window.setFrame(Self.frame(size: size, marker: marker, visible: visible), display: true)
            },
            send: send,
            iconViews: iconViews
        )
        let host = MenuBarRowHost(rootView: view)
        let size = NSSize(width: view.fittedWidth, height: min(host.fittingSize.height, visible.height))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(Self.frame(size: size, marker: marker, visible: visible), display: true)
        window.reset()
        window.makeKeyAndOrderFront(nil)
        monitorOutsideClicks(anchor: anchor, source: source) { send(.dismiss) }
        if window.isVisible, !items.isEmpty {
            activePreviews = previews
            previews.start(items)
        }
    }

    /// Fixed at the time of the click, so the popup doesn't follow later scrolling.
    func popupAnchor(for item: MenuBarRowItem) -> MenuBarPopupPlacement.Anchor? {
        guard window.isVisible, let visible = window.screen?.visibleFrame else { return nil }
        let row = window.frame
        return .init(
            icon: iconViews.frame(of: item) ?? CGRect(x: row.midX, y: row.minY, width: 0, height: row.height),
            row: row,
            visible: visible,
            // Not NSScreen.main, which is the screen with keyboard focus.
            primaryMaxY: CGDisplayBounds(CGMainDisplayID()).maxY
        )
    }

    // Programmatic teardown must never route a second user dismissal.
    func close() {
        if let session = store.session {
            store.send(.end(session))
        }
        hideWindow()
    }

    private func hideWindow() {
        activePreviews?.stop()
        activePreviews = nil
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        observations.removeAll()
        window.orderOut(nil)
        window.contentView = nil
    }

    static func frame(size: NSSize, marker: CGRect, visible: CGRect) -> CGRect {
        // On spacer-based systems most of the collapsed button is offscreen.
        let center = marker.width > NSStatusBar.system.thickness * 2
            ? marker.maxX - NSStatusBar.system.thickness / 2
            : marker.midX
        return CGRect(
            x: max(visible.minX, min(center - size.width / 2, visible.maxX - size.width)),
            y: max(visible.minY, min(visible.maxY, marker.minY - 4) - size.height),
            width: size.width, height: size.height
        )
    }

    private func icons(for items: [MenuBarRowItem]) -> [String: MenuBarOverflowView.AppArtwork] {
        var result: [String: MenuBarOverflowView.AppArtwork] = [:]
        for item in items where result[item.bundle] == nil {
            // The agent's generic app icon says nothing about a system item.
            guard !item.isSystem, item.bundle != MenuBarRowProcess.inputMenuBundle else { continue }
            let artworkBundle = item.bundle == "com.stablyai.orca.menu-bar" ? "com.stablyai.orca" : item.bundle
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: artworkBundle) {
                let image = NSWorkspace.shared.icon(forFile: url.path)
                var rect = CGRect(x: 0, y: 0, width: 26, height: 26)
                let hasColor = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
                    .map(MenuBarIconCapture.hasColor) ?? true
                result[item.bundle] = .init(image: image, needsTint: !hasColor)
            }
        }
        return result
    }

    private func systemSymbols(for items: [MenuBarRowItem]) -> [MenuBarRowItem: String] {
        let system = items.filter(\.isSystem)
        guard !system.isEmpty else { return [:] }
        let output = MenuBarSystemItem.OutputDevice.current()
        return Dictionary(
            system.map { ($0, MenuBarSystemItem.symbol(key: $0.key, output: output)) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    static func hitsDivider(_ point: CGPoint, marker: CGRect) -> Bool {
        marker.insetBy(dx: -6, dy: -3).contains(point)
    }

    static func dismisses(clickAt point: CGPoint, marker: CGRect?, inPopup: Bool) -> Bool {
        !inPopup && !(marker.map { hitsDivider(point, marker: $0) } ?? false)
    }

    private func monitorOutsideClicks(
        anchor: NSStatusBarButton, source: NSWindow, dismiss: @escaping @MainActor () -> Void
    ) {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self, weak source] event in
            MainActor.assumeIsolated {
                if event.window === self?.window {
                    self?.rowMouseDown?()
                } else if event.window !== source {
                    // Marker events are left for the controller to consume exactly once.
                    dismiss()
                }
            }
            return event
        }) {
            monitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self, weak anchor] event in
            MainActor.assumeIsolated {
                // MenuBarAgent can deliver the same press globally before AppKit
                // forwards it to the divider. Let the button toggle the panel once.
                let primaryMaxY = CGDisplayBounds(CGMainDisplayID()).maxY
                let point = event.cgEvent.map {
                    CGPoint(x: $0.location.x, y: primaryMaxY - $0.location.y)
                } ?? NSEvent.mouseLocation
                // Read now: a temporary reveal moves and narrows the divider.
                let marker = anchor.flatMap { button in
                    button.window?.convertToScreen(button.convert(button.bounds, to: nil))
                }
                let inPopup = self?.popupContains?(CGPoint(x: point.x, y: primaryMaxY - point.y)) ?? false
                if Self.dismisses(clickAt: point, marker: marker, inPopup: inPopup) { dismiss() }
            }
        }) {
            monitors.append(global)
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification))
            .receive(on: DispatchQueue.main)
            .sink { _ in dismiss() }
            .store(in: &observations)
    }
}
