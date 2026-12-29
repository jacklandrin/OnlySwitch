import AppKit
import SwiftUI

/// The second row's panel. It can give up key focus without disappearing.
final class MenuBarRowWindow: NSPanel {
    private(set) var acceptsKey = true
    override var canBecomeKey: Bool { acceptsKey }

    func yieldKey() {
        acceptsKey = false
        // Popovers sit below the pop-up menu level and must not be covered.
        level = .statusBar
        // Both happen in one run loop pass, so the key window changes without a visible flash.
        orderOut(nil)
        orderFrontRegardless()
    }

    func allowKey() {
        acceptsKey = true
        makeKey()
    }

    /// Restores key eligibility and the level before a new presentation.
    func reset() {
        acceptsKey = true
        level = .popUpMenu
    }
}

/// Lets the first click on a row that isn't key reach its buttons.
final class MenuBarRowHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Where each icon currently is, including the strip's horizontal scroll.
@MainActor
final class MenuBarIconViews {
    private struct Reference { weak var view: NSView? }
    private var views: [MenuBarRowItem: Reference] = [:]

    func register(_ view: NSView, for item: MenuBarRowItem) {
        views[item] = Reference(view: view)
    }

    func frame(of item: MenuBarRowItem) -> CGRect? {
        guard let view = views[item]?.view, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }
}
