import Foundation

public enum RemoteTrackpadButton: String, Codable, Equatable, Sendable { case left, right }

public enum RemoteTrackpadScrollPhase: String, Codable, Equatable, Sendable {
    case began, changed, ended, momentum, momentumEnded
}

public enum RemoteTrackpadSystemGesture: String, Codable, Equatable, Sendable {
    case missionControl, appExpose, previousSpace, nextSpace
}

public enum RemoteTrackpadEvent: Codable, Equatable, Sendable {
    /// Pointer delta in iOS points, already accelerated by the client. Posted as a drag while a button is held.
    case move(dx: Double, dy: Double)
    /// Content-follows-finger delta in points (positive dy = content moves down).
    case scroll(dx: Double, dy: Double, phase: RemoteTrackpadScrollPhase)
    /// Discrete click; `count` is the macOS click state (1 = single, 2 = double).
    case click(button: RemoteTrackpadButton, count: Int)
    case buttonDown(RemoteTrackpadButton)
    case buttonUp(RemoteTrackpadButton)
    /// +1 zoom in, -1 zoom out, one step per event.
    case zoom(step: Int)
    case system(RemoteTrackpadSystemGesture)
}

public struct RemoteTrackpadStatus: Codable, Equatable, Sendable {
    public let accessibilityGranted: Bool

    public init(accessibilityGranted: Bool) {
        self.accessibilityGranted = accessibilityGranted
    }
}

public enum RemoteTrackpadLimits {
    public static let maximumEventsPerBatch = 64
    public static let maximumDelta: Double = 4_000

    /// Drops non-finite values, clamps deltas, clamps click count to 1...3 and zoom to -1...1,
    /// and truncates to `maximumEventsPerBatch`. Both peers call it (client before sending, Mac on receipt).
    public static func sanitized(_ events: [RemoteTrackpadEvent]) -> [RemoteTrackpadEvent] {
        events.prefix(maximumEventsPerBatch).compactMap { event in
            switch event {
            case let .move(dx, dy):
                guard dx.isFinite, dy.isFinite else { return nil }
                return .move(dx: clamp(dx), dy: clamp(dy))
            case let .scroll(dx, dy, phase):
                guard dx.isFinite, dy.isFinite else { return nil }
                return .scroll(dx: clamp(dx), dy: clamp(dy), phase: phase)
            case let .click(button, count):
                return .click(button: button, count: min(3, max(1, count)))
            case let .zoom(step):
                guard step != 0 else { return nil }
                return .zoom(step: step > 0 ? 1 : -1)
            case .buttonDown, .buttonUp, .system:
                return event
            }
        }
    }

    private static func clamp(_ value: Double) -> Double { min(maximumDelta, max(-maximumDelta, value)) }
}

struct TrackpadStatusRequestPayload: Codable, Equatable, Sendable {
    let prompt: Bool
}
