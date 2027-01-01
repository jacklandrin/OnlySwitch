import AppKit
import ComposableArchitecture
import OnlyControl
import SwiftUI
import SystemMonitor
import Testing
@testable import AppFeature

/// The System Monitor tab and the status modules share one monitor, so removing the tab's panel must not stop it.
@MainActor
struct OnlyControlMonitorTabSwitchTests {
    @Test(arguments: [true, false])
    func leavingTheMonitorTabKeepsSamplingOnlyForStatusModules(hasStatusModule: Bool) async throws {
        var state = OnlyControlReducer.State()
        state.isWindowVisible = true
        state.layout = .init(
            layout: .init(
                entries: hasStatusModule ? [.init(id: "status.cpu", size: .small)] : [],
                removedIDs: ["media.radio"]
            ),
            storage: .loaded,
            catalog: [.init(
                kind: .systemStatus(.cpu), title: "CPU", symbolName: "cpu", iconData: nil,
                legacyOrderKey: nil, defaultWeight: 0
            )]
        )
        let store = Store(initialState: state) {
            OnlyControlReducer()
        } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        let panel = PanelPresence()
        let window = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: 400, height: 400),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Page(store: store, panel: panel))
        window.orderFrontRegardless()
        defer {
            window.contentView = nil
            window.close()
        }

        store.send(.selectedSectionChanged(.systemMonitor))
        try await waitUntil { panel.isMounted }
        #expect(store.systemMonitor.isSampling)

        store.send(.selectedSectionChanged(.controls))
        try await waitUntil { !panel.isMounted }

        #expect(store.systemMonitor.isVisible == hasStatusModule)
        #expect(store.systemMonitor.isSampling == hasStatusModule)
        store.send(.systemMonitor(.visibilityChanged(false)))
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            try #require(ContinuousClock.now < deadline, "Timed out")
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

@MainActor
private final class PanelPresence {
    var isMounted = false
}

/// Mounts the panel like `OnlyControlView`, without the pages that use live singletons.
private struct Page: View {
    let store: StoreOf<OnlyControlReducer>
    let panel: PanelPresence

    var body: some View {
        ZStack {
            if store.selectedSection == .systemMonitor {
                SystemMonitorPanelView(store: store.scope(state: \.systemMonitor, action: \.systemMonitor))
                    // SwiftUI runs the panel's own onDisappear before this outer one.
                    .onAppear { panel.isMounted = true }
                    .onDisappear { panel.isMounted = false }
            }
        }
    }
}
