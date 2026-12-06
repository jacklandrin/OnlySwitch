import AppKit
import CoreGraphics
import Extensions
import Foundation
import OSLog
import RemoteCore

/// Owns per-session synthetic input state (held buttons, cursor) and posts `CGEvent`s.
actor RemoteTrackpadEventPoster {
    static let shared = RemoteTrackpadEventPoster()

    private var sessions: [UUID: RemoteTrackpadInputState] = [:]
    private let source = CGEventSource(stateID: .hidSystemState)

    /// Synchronous on the actor (no suspension points), so `endSession` can never interleave mid-batch
    /// and resurrect a session's held buttons.
    func post(_ events: [RemoteTrackpadEvent], sessionID: UUID) {
        guard events.isEmpty == false else { return }
        let bounds = Self.displayBounds()
        // Re-seed from the real cursor so a physical mouse moved between batches is respected.
        var state = sessions[sessionID] ?? RemoteTrackpadInputState(cursor: Self.currentCursor())
        state.cursor = RemoteTrackpadInputPlan.clamp(Self.currentCursor(), to: bounds)
        for event in events {
            let inputs = RemoteTrackpadInputPlan.plan(event, state: &state, displayBounds: bounds)
            for input in inputs {
                perform(input)
            }
        }
        sessions[sessionID] = state
    }

    func endSession(_ sessionID: UUID) {
        guard var state = sessions.removeValue(forKey: sessionID) else { return }
        for input in RemoteTrackpadInputPlan.releaseAll(state: &state) {
            perform(input)
        }
    }

    private func perform(_ input: RemoteSyntheticInput) {
        switch input {
        case let .mouseMove(point, dragging):
            postMouse(point: point, button: dragging, kind: .move)
        case let .mouseButton(button, isDown, point, clickState):
            postMouse(point: point, button: button, kind: isDown ? .down : .up, clickState: clickState)
        case let .scroll(dx, dy, scrollPhase, momentumPhase):
            postScroll(dx: dx, dy: dy, scrollPhase: scrollPhase, momentumPhase: momentumPhase)
        case let .key(code, flags):
            postKey(code: code, flags: flags)
        case let .openMissionControl(appExpose):
            Task { @MainActor in await Self.openMissionControl(appExpose: appExpose) }
        }
    }

    private enum MouseKind { case move, down, up }

    private func postMouse(point: CGPoint, button: RemoteTrackpadButton?, kind: MouseKind, clickState: Int = 1) {
        let type: CGEventType
        switch (button, kind) {
        case (nil, _): type = .mouseMoved
        case (.left?, .move): type = .leftMouseDragged
        case (.right?, .move): type = .rightMouseDragged
        case (.left?, .down): type = .leftMouseDown
        case (.left?, .up): type = .leftMouseUp
        case (.right?, .down): type = .rightMouseDown
        case (.right?, .up): type = .rightMouseUp
        }
        let cgButton: CGMouseButton = button == .right ? .right : .left
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: point,
            mouseButton: cgButton
        ) else {
            Logger.remote.error("Trackpad could not create a mouse event")
            return
        }
        if kind != .move {
            event.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
        }
        event.post(tap: .cghidEventTap)
    }

    private func postScroll(dx: Int32, dy: Int32, scrollPhase: Int64, momentumPhase: Int64) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 2,
            wheel1: dy,
            wheel2: dx,
            wheel3: 0
        ) else {
            Logger.remote.error("Trackpad could not create a scroll event")
            return
        }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: scrollPhase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentumPhase)
        event.post(tap: .cghidEventTap)
    }

    private func postKey(code: CGKeyCode, flags: CGEventFlags) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown) else {
                Logger.remote.error("Trackpad could not create a key event")
                return
            }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }

    @MainActor
    private static func openMissionControl(appExpose: Bool) async {
        let configuration = NSWorkspace.OpenConfiguration()
        if appExpose { configuration.arguments = ["2"] }
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        } catch {
            Logger.remote.error("Trackpad could not open Mission Control: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func currentCursor() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private static func displayBounds() -> [CGRect] {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }
}
