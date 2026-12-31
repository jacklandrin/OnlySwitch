import AppKit
import OSLog
import Extensions

/// Hides the notch by drawing a black, click-through strip behind the menu bar.
/// Works with any wallpaper (still, Aerial/video, third-party) because the wallpaper is never modified.
@MainActor
final class NotchCoverController {
    static let shared = NotchCoverController()

    #if DEBUG
    nonisolated static let allowsNotchlessScreens = true
    #else
    nonisolated static let allowsNotchlessScreens = false
    #endif

    private var panels: [CGDirectDisplayID: NSPanel] = [:]
    private var observers: [NSObjectProtocol] = []
    private let menuBarBackground = MenuBarBackgroundSuppressor(client: .live, defaults: .standard)
    /// Set once the user toggles the switch; after that a legacy wallpaper found on
    /// another Space is only restored, never used to turn the overlay back on.
    private var hasUserChosenState = false

    var isEnabled: Bool { Preferences.shared.hideTopNotch }

    /// Call once at launch. Converts old wallpaper-based state, then applies the preference.
    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in NotchCoverController.shared.refresh() }
        })
        // Old processed wallpapers may still be set on other Spaces; restore them as they appear.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in NotchCoverController.shared.migrateLegacyWallpapers() }
        })
        // The strip vanishes with the app, so give the menu bar background back; the next
        // launch suppresses it again. Synchronous because a Task would not run before exit.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                NotchCoverController.shared.menuBarBackground.setSuppressed(false)
            }
        })
        migrateLegacyWallpapers()
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        hasUserChosenState = true
        migrateLegacyWallpapers()
        Preferences.shared.hideTopNotch = enabled
        refresh()
    }

    nonisolated static func hasCoverableScreen() -> Bool {
        NSScreen.screens.contains { coverFrame(for: $0) != nil }
    }

    private func refresh() {
        guard isEnabled else {
            panels.values.forEach { $0.orderOut(nil) }
            panels.removeAll()
            menuBarBackground.setSuppressed(false)
            return
        }
        var active = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            guard let frame = Self.coverFrame(for: screen) else { continue }
            let id = screen.displayID
            active.insert(id)
            let panel = panels[id] ?? makePanel()
            panels[id] = panel
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
        }
        for id in Set(panels.keys).subtracting(active) {
            panels.removeValue(forKey: id)?.orderOut(nil)
        }
        menuBarBackground.setSuppressed(!panels.isEmpty)
    }

    /// Restores legacy processed wallpapers on the active Space. Until the user toggles the
    /// switch, finding one means the notch was hidden there, so the overlay takes over.
    private func migrateLegacyWallpapers() {
        guard let store = TopNotchWallpaperStore.live else { return }
        let found = LegacyNotchWallpaperMigration(store: store).run(
            screens: NSScreen.screens,
            currentURL: { NSWorkspace.shared.desktopImageURL(for: $0) },
            setURL: { url, screen in
                (try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])) != nil
            }
        )
        if found && !hasUserChosenState && !Preferences.shared.hideTopNotch {
            Logger.internalSwitch.info("adopting legacy Hide Notch state as overlay")
            Preferences.shared.hideTopNotch = true
            refresh()
        }
    }

    nonisolated private static func coverFrame(for screen: NSScreen) -> CGRect? {
        NotchCoverLayout.coverFrame(
            screenFrame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            visibleFrameMaxY: screen.visibleFrame.maxY,
            fallbackHeight: NSStatusBar.system.thickness,
            allowsNotchlessScreens: allowsNotchlessScreens
        )
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Just above the wallpaper: below desktop icons, normal windows and the menu bar.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        return panel
    }
}
