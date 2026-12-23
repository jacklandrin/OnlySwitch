import AppKit
import ComposableArchitecture
import DesktopPet
import ScreenGuide
import SwiftUI

/// Mirrors Screen Guide state onto the panel, the highlight and the pet. Holds no feature logic.
@MainActor
final class ScreenGuideCoordinator {
    private let store = Store(initialState: ScreenGuideFeature.State()) { ScreenGuideFeature() } withDependencies: {
        $0.screenGuideModel = .app
        $0.screenGuideScreen = .app
        $0.screenGuidePreferences = .app
    }
    private let panel = ScreenGuidePanel()
    private let overlay = ScreenGuideHighlightOverlay()
    private let pet: @MainActor () -> DesktopPetController?
    private var size = CGSize(width: ScreenGuideView.width, height: 140)
    private var announcedPhase: ScreenGuideFeature.Phase?

    init(pet: @escaping @MainActor () -> DesktopPetController?) {
        self.pet = pet
        panel.onCancel = { [weak self] in self?.store.send(.dismissTapped) }
        panel.contentView = NSHostingView(rootView: ScreenGuideView(
            store: store,
            onChooseModel: { [weak self] in
                self?.store.send(.dismissTapped)
                SettingsVM.shared.selection = .ModelProviders
                SettingsWindow.shared.show()
            },
            onSizeChange: { [weak self] size in
                guard let self, self.size != size else { return }
                self.size = size
                layout()
            }
        ))
        observe()
        observeFrontApp()
    }

    /// The shortcut also closes the bubble, because Escape reaches it only while the panel has the keyboard.
    func toggle() {
        if store.context == nil {
            store.send(.invoked(ScreenGuideWindows.currentContext()))
        } else {
            store.send(.dismissTapped)
        }
    }

    private func observe() {
        withObservationTracking {
            _ = (store.context, store.phase, store.highlight)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.render()
                self?.observe()
            }
        }
    }

    /// Covers a highlight without a window to watch, and removes the others sooner than their next check.
    private func observeFrontApp() {
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            // Never removed: the coordinator lives as long as the app.
            _ = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier
                MainActor.assumeIsolated { self?.frontChanged(to: pid) }
            }
        }
    }

    /// `pid` is nil when the Space changed.
    private func frontChanged(to pid: pid_t?) {
        guard store.highlight != nil else { return }
        if let pid, [store.context?.pid, ProcessInfo.processInfo.processIdentifier].contains(pid) { return }
        store.send(.highlightExpired)
    }

    private func render() {
        guard store.context != nil else {
            panel.orderOut(nil)
            overlay.hide()
            pet()?.endGuide()
            announcedPhase = nil
            return
        }
        layout()
        if !panel.isVisible { panel.makeKeyAndOrderFront(nil) }
        if store.phase == .asking, !panel.isKeyWindow { panel.makeKey() }
        announce()
    }

    private func layout() {
        guard let context = store.context else { return }
        let pet = pet().flatMap { $0.isVisible ? $0 : nil }
        if let target = store.highlight.map(appKit), let screen = screen(at: target) {
            overlay.show(target)
            var anchor = target
            if let pet {
                anchor = ScreenGuidePlacement.frame(size: pet.guideSize, beside: target, in: screen.visibleFrame)
                pet.beginGuide(at: anchor)
            }
            panel.setFrame(ScreenGuidePlacement.frame(
                size: size, beside: anchor, avoiding: [target], in: screen.visibleFrame
            ), display: true)
            return
        }
        overlay.hide()
        pet?.endGuide()
        if let pet, let screen = screen(at: pet.anchorFrame) {
            panel.setFrame(ScreenGuidePlacement.frame(size: size, beside: pet.anchorFrame, in: screen.visibleFrame), display: true)
        } else if let visible = (NSScreen.screens.first { $0.displayID == context.displayID } ?? .main)?.visibleFrame {
            let origin = CGPoint(x: visible.midX - size.width / 2, y: visible.maxY - visible.height / 5 - size.height)
            panel.setFrame(ScreenGuidePlacement.clamped(CGRect(origin: origin, size: size), to: visible), display: true)
        }
    }

    private func announce() {
        guard announcedPhase != store.phase else { return }
        announcedPhase = store.phase
        let text: String
        switch store.phase {
        case .thinking: text = ScreenGuideStrings.text("Screen Guide Thinking")
        case let .answered(answer):
            text = store.highlight == nil
                ? answer : answer + " " + ScreenGuideStrings.text("Screen Guide Highlight Announcement")
        case let .failed(failure): text = ScreenGuideStrings.text(failure.messageKey)
        default: return
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func appKit(_ rect: CGRect) -> CGRect {
        ScreenGuideGeometry.appKitRect(fromGlobal: rect, primaryHeight: NSScreen.screens.first?.frame.maxY ?? 0)
    }

    private func screen(at rect: CGRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }
            ?? NSScreen.screens.first { $0.frame.intersects(rect) }
    }
}
