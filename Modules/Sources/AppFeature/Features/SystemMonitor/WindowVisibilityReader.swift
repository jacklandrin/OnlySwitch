import AppKit
import SwiftUI

/// Reports whether the window that contains it is on screen.
///
/// `onDisappear` is not enough: a closed popover keeps its views mounted.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> WindowVisibilityView {
        let view = WindowVisibilityView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: WindowVisibilityView, context: Context) {}

    static func dismantleNSView(_ view: WindowVisibilityView, coordinator: ()) {
        view.stop()
    }
}

final class WindowVisibilityView: NSView {
    var onChange: @MainActor (Bool) -> Void = { _ in }
    private var observation: NSKeyValueObservation?
    private var isReportedVisible = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observation = window?.observe(\.isVisible) { [weak self] _, _ in
            // AppKit changes the visibility of a window on the main thread.
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func stop() {
        observation = nil
        report(false)
    }

    private func refresh() {
        report(window?.isVisible == true)
    }

    private func report(_ isVisible: Bool) {
        guard isVisible != isReportedVisible else { return }
        isReportedVisible = isVisible
        // Not during a view update. The queue keeps the order.
        DispatchQueue.main.async { [onChange] in onChange(isVisible) }
    }
}
