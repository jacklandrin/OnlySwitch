import AppKit
import SwiftUI
import Testing
@testable import AppFeature

@MainActor
struct MenuBarRowWindowTests {
    private func makeWindow() -> MenuBarRowWindow {
        let window = MenuBarRowWindow(
            contentRect: CGRect(x: -20_000, y: -20_000, width: 40, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.reset()
        return window
    }

    @Test func yieldingKeyKeepsWindowAndContent() {
        let window = makeWindow()
        defer { window.orderOut(nil) }
        let content = NSView()
        window.contentView = content
        window.orderFrontRegardless()
        #expect(window.canBecomeKey)
        window.yieldKey()
        #expect(window.isVisible)
        #expect(window.canBecomeKey == false)
        #expect(window.contentView === content)
    }

    @Test func toolInteractionRestoresKeyEligibility() {
        let window = makeWindow()
        defer { window.orderOut(nil) }
        window.yieldKey()
        window.allowKey()
        #expect(window.canBecomeKey)
    }

    @Test("A yielded row doesn't cover popovers, and a new presentation starts on top")
    func yieldedWindowUsesPopoverLevel() {
        let window = makeWindow()
        defer { window.orderOut(nil) }
        #expect(window.level == .popUpMenu)
        window.yieldKey()
        #expect(window.level == .statusBar)
        window.reset()
        #expect(window.level == .popUpMenu)
        #expect(window.canBecomeKey)
    }

    @Test func hostAcceptsFirstMouse() {
        #expect(MenuBarRowHost(rootView: EmptyView()).acceptsFirstMouse(for: nil))
    }

    @Test func secondaryTargetAcceptsFirstMouse() {
        #expect(MenuBarOverflowView.SecondaryClickTarget.Target().acceptsFirstMouse(for: nil))
    }
}
