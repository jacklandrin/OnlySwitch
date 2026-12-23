import AppKit
import SwiftUI

/// A click-through ring around a control.
@MainActor
final class ScreenGuideHighlightOverlay {
    private static let padding: CGFloat = 10
    private var panel: NSPanel?

    /// `coversMenuBar` is for menu commands, whose title is above every normal window.
    func show(_ target: CGRect, coversMenuBar: Bool = false) {
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.level = coversMenuBar ? .popUpMenu : .floating
        panel.setFrame(target.insetBy(dx: -Self.padding, dy: -Self.padding), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: ScreenGuideHighlightRing())
        return panel
    }
}

private struct ScreenGuideHighlightRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    var body: some View {
        // The white edge keeps the ring visible on accent-coloured and dark content.
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(.white, lineWidth: 5)
            .overlay(RoundedRectangle(cornerRadius: 9).inset(by: 1).strokeBorder(Color.accentColor, lineWidth: 3))
            .padding(2)
            .opacity(isDimmed ? 0.45 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: isDimmed)
            .onAppear { isDimmed = !reduceMotion }
            .accessibilityHidden(true)
    }
}
