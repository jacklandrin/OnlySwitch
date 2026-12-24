import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Accepts typing without activating OnlySwitch, so the window being asked about stays in front.
final class ScreenGuidePanel: NSPanel {
    var onCancel: (() -> Void)?
    /// Something else got the keyboard, for example after a click in the other app.
    var onKeyboardLost: (() -> Void)?

    /// False during a run, so the app being operated keeps the keyboard and no key can press Confirm. True there only
    /// while the user types into the panel.
    var takesKeyboard = true {
        didSet {
            guard !takesKeyboard, isKeyWindow else { return }
            // AppKit gives the keyboard back only when a key window leaves the screen.
            orderOut(nil)
            orderFrontRegardless()
        }
    }

    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }
    override func resignKey() {
        super.resignKey()
        onKeyboardLost?()
    }
    override func cancelOperation(_ sender: Any?) { onCancel?() }

    /// AppKit turns Escape into `cancelOperation` only for text views, and most phases have none.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) { onCancel?() } else { super.keyDown(with: event) }
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        if #available(macOS 26.0, *) { hasShadow = false } else { hasShadow = true }
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }
}

/// Without this, the first click on a window of an inactive app that is not key would do nothing.
final class ScreenGuideHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
