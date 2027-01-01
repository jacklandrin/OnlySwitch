#if os(macOS)
import AppKit
import Testing
@testable import HomeAssistant

/// The popover, Only Control and the settings window keep their views while closed, so hosting follows the
/// visibility of the window.
@MainActor
struct HomeAssistantHostTests {
    private func makeWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: .borderless, backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        return window
    }

    @Test func aViewIsVisibleExactlyWhileItsWindowIsShown() {
        let window = makeWindow()
        defer { window.close() }
        let view = HomeAssistantVisibilityView()
        var reports: [Bool] = []
        view.onChange = { reports.append($0) }

        window.contentView?.addSubview(view)
        #expect(reports.isEmpty, "A hidden window is no host")
        window.orderFrontRegardless()
        #expect(reports == [true])
        window.orderOut(nil)
        #expect(reports == [true, false])
        window.orderFrontRegardless()
        window.close()
        #expect(reports == [true, false, true, false])
    }

    @Test func leavingTheWindowAndDismantlingReleaseTheHost() {
        let window = makeWindow()
        defer { window.close() }
        window.orderFrontRegardless()
        let view = HomeAssistantVisibilityView()
        var reports: [Bool] = []
        view.onChange = { reports.append($0) }

        window.contentView?.addSubview(view)
        view.removeFromSuperview()
        #expect(reports == [true, false])

        window.contentView?.addSubview(view)
        view.stop()
        #expect(reports == [true, false, true, false])
        window.orderOut(nil)
        #expect(reports.count == 4)
    }
}
#endif
