import CoreGraphics
import Foundation
import RemoteCore

/// High-level gesture emitted by the classifier; the reducer turns these into wire events.
enum RemoteTrackpadGesture: Equatable, Sendable {
    /// Already accelerated pointer delta.
    case pointer(dx: Double, dy: Double)
    /// 1 finger is a left click, 2 fingers a right click.
    case tap(fingers: Int, count: Int)
    /// Tap-then-hold drag.
    case dragBegan, dragEnded
    case scroll(dx: Double, dy: Double, phase: RemoteTrackpadScrollPhase)
    /// +1 / -1 per threshold crossing.
    case pinch(step: Int)
    case swipe(fingers: Int, direction: Direction)

    enum Direction: Equatable, Sendable { case up, down, left, right }
}

/// One touch sample in view points; `id` is stable for a finger's lifetime.
struct RemoteTrackpadTouch: Equatable, Sendable {
    let id: Int
    let location: CGPoint
}
