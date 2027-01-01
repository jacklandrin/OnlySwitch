#if os(macOS)
import AppKit
import ComposableArchitecture
import SwiftUI

/// Reports whether it is in a window that is on screen.
///
/// `onDisappear` is not enough: the popover, Only Control and the settings window keep their views while
/// they are closed.
final class HomeAssistantVisibilityView: NSView {
    var onChange: @MainActor (Bool) -> Void = { _ in }
    private var observation: NSKeyValueObservation?
    private(set) var isReportedVisible = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observation = window?.observe(\.isVisible) { [weak self] _, _ in
            // AppKit changes the visibility of a window on the main thread.
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        report(window?.isVisible == true)
    }

    func report(_ isVisible: Bool) {
        guard isVisible != isReportedVisible else { return }
        isReportedVisible = isVisible
        onChange(isVisible)
    }

    func stop() {
        observation = nil
        report(false)
    }
}

private struct HomeAssistantVisibilityReader: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> HomeAssistantVisibilityView {
        let view = HomeAssistantVisibilityView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: HomeAssistantVisibilityView, context: Context) {}

    static func dismantleNSView(_ view: HomeAssistantVisibilityView, coordinator: ()) {
        view.stop()
    }
}

private struct HomeAssistantHostModifier: ViewModifier {
    let store: StoreOf<HomeAssistantFeature>
    @State private var hostID = UUID()

    func body(content: Content) -> some View {
        content.background(
            HomeAssistantVisibilityReader { [store, hostID] isVisible in
                // Not during a view update. The queue keeps the order.
                DispatchQueue.main.async {
                    store.send(isVisible ? .appeared(hostID: hostID) : .disappeared(hostID: hostID))
                }
            }
            .accessibilityHidden(true)
        )
    }
}

extension View {
    /// Keeps the connection open while this view is on screen.
    func homeAssistantHost(_ store: StoreOf<HomeAssistantFeature>) -> some View {
        modifier(HomeAssistantHostModifier(store: store))
    }
}
#endif
