import AppKit
import ComposableArchitecture
import Foundation
import SwiftUI
import SystemMonitor
import Testing
@testable import AppFeature

/// Closing the popover keeps its hosting controller, so `onDisappear` never fires. The panel must stop sampling
/// when its window leaves the screen, even though the view stays mounted.
@MainActor
struct SystemMonitorPanelVisibilityTests {
    @Test func hidingTheHostStopsSamplingWhileThePanelStaysMounted() async throws {
        let panel = HostedPanel(isHostVisible: true)
        defer { panel.close() }
        try await waitUntil("the visible panel starts sampling") { panel.streams.startCount == 1 }
        try #require(panel.store.isSampling)

        panel.setHostVisible(false)

        try await waitUntil("hiding the host ends the stream") { panel.streams.terminationCount == 1 }
        #expect(panel.store.isSampling == false)
        #expect(panel.store.isVisible == false)
        #expect(panel.streams.startCount == 1)
        #expect(panel.lifecycle.disappearCount == 0, "The panel must stay mounted for this test to mean anything")
    }

    @Test func showingTheHostAgainStartsExactlyOneNewStream() async throws {
        let panel = HostedPanel(isHostVisible: true)
        defer { panel.close() }
        try await waitUntil("the visible panel starts sampling") { panel.streams.startCount == 1 }
        panel.setHostVisible(false)
        try await waitUntil("hiding the host ends the stream") { panel.streams.terminationCount == 1 }

        panel.setHostVisible(true)

        try await waitUntil("showing the host starts sampling again") { panel.streams.startCount == 2 }
        #expect(panel.store.isSampling)
        #expect(panel.streams.terminationCount == 1)

        // Ending the new stream flushes pending work, so an extra stream would be counted by now.
        panel.setHostVisible(false)
        try await waitUntil("hiding the host ends the new stream") { panel.streams.terminationCount == 2 }
        #expect(panel.streams.startCount == 2)
        #expect(panel.lifecycle.appearCount == 1)
        #expect(panel.lifecycle.disappearCount == 0)
    }

    @Test func appearingInAHiddenHostStartsNoStream() async throws {
        let panel = HostedPanel(isHostVisible: false)
        defer { panel.close() }
        try await waitUntil("the panel appears") { panel.lifecycle.appearCount == 1 }

        // The reducer sets these synchronously on `visibilityChanged(true)`, before any stream opens.
        #expect(panel.store.isSampling == false)
        #expect(panel.store.isVisible == false)

        // The first stream ever opened must be the one caused by showing the host.
        panel.setHostVisible(true)
        try await waitUntil("showing the host starts sampling") { panel.streams.startCount >= 1 }
        #expect(panel.streams.startCount == 1)
        #expect(panel.streams.terminationCount == 0)
    }

    private struct WaitTimeout: Error, CustomStringConvertible {
        let description: String
    }

    /// Polls `condition` and throws when it does not hold in time. The timeout only bounds failures.
    private func waitUntil(
        _ expectation: String,
        timeout: Duration = .seconds(10),
        condition: () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while condition() == false {
            guard clock.now < deadline else {
                throw WaitTimeout(description: "Timed out waiting until \(expectation)")
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

/// The real panel in an offscreen window, with a stand-in for the system collector.
@MainActor
private final class HostedPanel {
    let streams = StreamRecorder()
    let lifecycle = LifecycleRecorder()
    let store: StoreOf<SystemMonitorReducer>
    private let window: NSWindow

    init(isHostVisible: Bool) {
        let streams = streams
        store = Store(initialState: SystemMonitorReducer.State()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor.snapshots = { streams.makeStream() }
        }
        let host = NSHostingView(rootView: PanelRoot(store: store, lifecycle: lifecycle))
        window = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: 400, height: 400),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        setHostVisible(isHostVisible)
        host.layoutSubtreeIfNeeded()
    }

    /// Shows or hides the window and keeps its views, like opening or closing the popover does.
    func setHostVisible(_ isHostVisible: Bool) {
        if isHostVisible {
            window.orderFrontRegardless()
        } else {
            window.orderOut(nil)
        }
    }

    func close() {
        window.contentView = nil
        window.close()
    }
}

private struct PanelRoot: View {
    let store: StoreOf<SystemMonitorReducer>
    let lifecycle: LifecycleRecorder

    var body: some View {
        SystemMonitorPanelContainer(store: store)
            .onAppear { lifecycle.appearCount += 1 }
            .onDisappear { lifecycle.disappearCount += 1 }
    }
}

@MainActor
private final class LifecycleRecorder {
    var appearCount = 0
    var disappearCount = 0
}

/// Counts streams that stay open until their consumer is cancelled. The lock guards both counters because
/// streams start and terminate off the main actor.
private final class StreamRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var starts = 0
    private var terminations = 0

    var startCount: Int { lock.withLock { starts } }
    var terminationCount: Int { lock.withLock { terminations } }

    func makeStream() -> AsyncThrowingStream<SystemMonitorSnapshot, Error> {
        AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in
                self.lock.withLock { self.terminations += 1 }
            }
            lock.withLock { starts += 1 }
        }
    }
}
