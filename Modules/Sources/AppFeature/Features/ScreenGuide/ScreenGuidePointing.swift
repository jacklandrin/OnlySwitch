import CoreGraphics

/// Places are in global top-left coordinates, as `CGEvent` uses them.
enum ScreenGuidePointerEvent: Equatable, Sendable {
    case move(CGPoint)
    case down(CGPoint, count: Int)
    case drag(CGPoint)
    case up(CGPoint, count: Int)
    /// Points the contents move down by. Negative shows what is further down.
    case wheel(CGPoint, dy: Int32)

    var place: CGPoint {
        switch self {
        case let .move(place), let .down(place, _), let .drag(place), let .up(place, _), let .wheel(place, _): place
        }
    }
}

/// The real pointer, so tests can replace it. There is deliberately nothing here for keys or other buttons.
protocol ScreenGuidePointing: Sendable {
    func location() -> CGPoint
    /// Whether a mouse button is held, by the user as long as nothing was posted.
    func isPressed() -> Bool
    /// False when nothing was posted.
    func post(_ event: ScreenGuidePointerEvent) -> Bool
}

struct ScreenGuideMouse: ScreenGuidePointing {
    /// Marks these events, so they can be told from the user's.
    static let tag: Int64 = 0x534B_5957

    /// Without an answer, nothing may be taken for the expected place.
    func location() -> CGPoint { CGEvent(source: nil)?.location ?? CGPoint(x: CGFloat.infinity, y: .infinity) }

    func isPressed() -> Bool {
        [CGMouseButton.left, .right, .center].contains { CGEventSource.buttonState(.combinedSessionState, button: $0) }
    }

    func post(_ event: ScreenGuidePointerEvent) -> Bool {
        guard let event = Self.make(event) else { return false }
        event.post(tap: .cghidEventTap)
        return true
    }

    static func make(_ event: ScreenGuidePointerEvent) -> CGEvent? {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return nil }
        source.userData = tag
        // By default the user's own mouse and keys may be held back after a posted event and during a drag. Then neither
        // moving the mouse nor Escape would stop anything.
        source.localEventsSuppressionInterval = 0
        let everything: CGEventFilterMask = [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents]
        for state in [CGEventSuppressionState.eventSuppressionStateSuppressionInterval, .eventSuppressionStateRemoteMouseDrag] {
            source.setLocalEventsFilterDuringSuppressionState(everything, state: state)
        }
        if case let .wheel(place, dy) = event {
            guard let result = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0) else { return nil }
            result.location = place
            // With Shift it would scroll sideways, with Control or Command it can zoom.
            result.flags = []
            return result
        }
        let type: CGEventType, clicks: Int
        switch event {
        case .move: (type, clicks) = (.mouseMoved, 0)
        case let .down(_, count): (type, clicks) = (.leftMouseDown, count)
        case .drag: (type, clicks) = (.leftMouseDragged, 1)
        case let .up(_, count): (type, clicks) = (.leftMouseUp, count)
        case .wheel: return nil
        }
        guard let result = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: event.place, mouseButton: .left)
        else { return nil }
        result.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        // A key the user happens to hold must not turn a click into another command.
        result.flags = []
        return result
    }
}
