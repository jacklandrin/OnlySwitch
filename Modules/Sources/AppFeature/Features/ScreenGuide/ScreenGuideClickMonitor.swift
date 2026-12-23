import AppKit
import ScreenGuide

/// Notes where the user clicks in other apps while a step is shown. It sees only the end of left clicks, never keys, and
/// cannot change or delay them.
@MainActor
final class ScreenGuideClickMonitor {
    private var monitor: Any?
    private var points: [CGPoint] = []

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            MainActor.assumeIsolated { self?.note(NSEvent.mouseLocation) }
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        points = []
    }

    /// The clicks since the last call, in global top-left coordinates.
    func take() -> [CGPoint] {
        defer { points = [] }
        return points
    }

    private func note(_ location: CGPoint) {
        let place = CGRect(origin: location, size: .zero)
        points.append(ScreenGuideGeometry.appKitRect(fromGlobal: place, primaryHeight: NSScreen.screens.first?.frame.maxY ?? 0).origin)
    }
}
