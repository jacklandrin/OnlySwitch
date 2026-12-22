import AppKit
import Combine
import ComposableArchitecture
import SwiftUI

@MainActor
final class MenuBarOverflowPanel {
    private final class Window: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private let window = Window(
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
            guard let outcome = self.store.outcome else { return }
            // Relinquish key focus before the controller attempts a native menu press.
            self.hideWindow()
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
            send: send
        )
        let host = NSHostingView(rootView: view)
        let size = NSSize(width: view.fittedWidth, height: min(host.fittingSize.height, visible.height))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(Self.frame(size: size, marker: marker, visible: visible), display: true)
        window.makeKeyAndOrderFront(nil)
        monitorOutsideClicks(source: source, marker: marker) { send(.dismiss) }
        if window.isVisible, !items.isEmpty {
            activePreviews = previews
            previews.start(items)
        }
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

    private func monitorOutsideClicks(source: NSWindow, marker: CGRect, dismiss: @escaping @MainActor () -> Void) {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak window, weak source] event in
            MainActor.assumeIsolated {
                // Leave marker events for the controller to consume exactly once.
                if event.window !== window, event.window !== source { dismiss() }
            }
            return event
        }) {
            monitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated {
                // MenuBarAgent can deliver the same press globally before AppKit
                // forwards it to the divider. Let the button toggle the panel once.
                let point = event.cgEvent.map {
                    CGPoint(x: $0.location.x, y: CGDisplayBounds(CGMainDisplayID()).maxY - $0.location.y)
                } ?? NSEvent.mouseLocation
                guard !Self.hitsDivider(point, marker: marker) else { return }
                dismiss()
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
