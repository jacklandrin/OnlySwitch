import CoreGraphics
import Foundation
import RemoteCore

/// A pure touch state machine. Every call receives the full current touch set, so it is independent of UIKit.
struct RemoteTrackpadGestureClassifier: Equatable, Sendable {
    struct Configuration: Equatable, Sendable {
        var tapMaxDuration: Duration = .milliseconds(250)
        var tapMaxMovement: Double = 10
        var multiTapInterval: Duration = .milliseconds(300)
        var multiTapRadius: Double = 30
        var pinchStepRatio: Double = 1.18
        var swipeThreshold: Double = 70
    }

    private enum Mode: Equatable, Sendable {
        case idle
        case undecided
        case pointing
        case dragging
        case scrolling
        case pinching
        case swiping(fired: Bool)
        /// Finger count changed mid-gesture; wait for every finger to lift before reacting again.
        case ignoring
    }

    private struct LastTap: Equatable, Sendable {
        let end: Duration
        let location: CGPoint
        let count: Int
    }

    let configuration: Configuration
    private var mode: Mode = .idle
    private var fingerIDs: Set<Int> = []
    private var sequenceStart: Duration = .zero
    private var peakFingers = 0
    private var maxMovement = 0.0
    private var baselineCentroid: CGPoint = .zero
    private var lastCentroid: CGPoint = .zero
    private var lastSampleTime: Duration = .zero
    private var pinchBaseline = 0.0
    private var tapCount = 1
    private var isDragCandidate = false
    private var lastTap: LastTap?

    init(configuration: Configuration = .init()) {
        self.configuration = configuration
    }

    /// `time` is a monotonic instant expressed as Duration since an arbitrary origin (test-controllable).
    mutating func touchesChanged(_ touches: [RemoteTrackpadTouch], at time: Duration) -> [RemoteTrackpadGesture] {
        let ids = Set(touches.map(\.id))
        if mode == .idle {
            guard touches.isEmpty == false else { return [] }
            beginSequence(touches, at: time)
            return []
        }
        guard touches.isEmpty == false else { return finish(at: time) }
        if ids != fingerIDs {
            return fingersChanged(touches, ids: ids, at: time)
        }
        return moved(touches, at: time)
    }

    /// Called when the system cancels touches (incoming call, view disappears); ends drag and scroll cleanly.
    mutating func cancel() -> [RemoteTrackpadGesture] {
        let output = endCurrentMode()
        lastTap = nil
        resetSequence()
        return output
    }

    // MARK: Sequence lifecycle

    private mutating func beginSequence(_ touches: [RemoteTrackpadTouch], at time: Duration) {
        let centroid = Self.centroid(of: touches)
        mode = .undecided
        fingerIDs = Set(touches.map(\.id))
        sequenceStart = time
        peakFingers = touches.count
        maxMovement = 0
        baselineCentroid = centroid
        lastCentroid = centroid
        lastSampleTime = time
        pinchBaseline = Self.spread(of: touches)
        isDragCandidate = false
        tapCount = 1
        if touches.count == 1, let previous = lastTap,
           time - previous.end <= configuration.multiTapInterval,
           Self.distance(centroid, previous.location) <= configuration.multiTapRadius {
            isDragCandidate = true
            tapCount = previous.count >= 3 ? 1 : previous.count + 1
        }
    }

    private mutating func finish(at time: Duration) -> [RemoteTrackpadGesture] {
        var output: [RemoteTrackpadGesture] = []
        if mode == .undecided,
           time - sequenceStart <= configuration.tapMaxDuration,
           maxMovement <= configuration.tapMaxMovement,
           (1...2).contains(peakFingers) {
            if peakFingers == 1 {
                output = [.tap(fingers: 1, count: tapCount)]
                lastTap = LastTap(end: time, location: lastCentroid, count: tapCount)
            } else {
                output = [.tap(fingers: 2, count: 1)]
                lastTap = nil
            }
        } else {
            output = endCurrentMode()
            lastTap = nil
        }
        resetSequence()
        return output
    }

    private mutating func fingersChanged(
        _ touches: [RemoteTrackpadTouch],
        ids: Set<Int>,
        at time: Duration
    ) -> [RemoteTrackpadGesture] {
        let centroid = Self.centroid(of: touches)
        var output: [RemoteTrackpadGesture] = []
        switch mode {
        case .undecided:
            // A finger landing or lifting shifts the centroid; re-baseline instead of reading it as movement.
            peakFingers = max(peakFingers, touches.count)
            baselineCentroid = centroid
            maxMovement = 0
            pinchBaseline = Self.spread(of: touches)
        case let .swiping(fired) where touches.count >= 3:
            mode = .swiping(fired: fired)
            baselineCentroid = centroid
        case .idle, .ignoring:
            break
        case .pointing, .dragging, .scrolling, .pinching, .swiping:
            output = endCurrentMode()
            mode = .ignoring
        }
        fingerIDs = ids
        lastCentroid = centroid
        lastSampleTime = time
        return output
    }

    private mutating func moved(_ touches: [RemoteTrackpadTouch], at time: Duration) -> [RemoteTrackpadGesture] {
        let centroid = Self.centroid(of: touches)
        let elapsed = time - lastSampleTime
        let delta = CGVector(dx: centroid.x - lastCentroid.x, dy: centroid.y - lastCentroid.y)
        defer {
            lastCentroid = centroid
            lastSampleTime = time
        }
        switch mode {
        case .idle, .ignoring:
            return []
        case .undecided:
            return decide(touches, centroid: centroid, elapsed: elapsed)
        case .pointing, .dragging:
            guard delta != .zero else { return [] }
            return [pointer(delta, elapsed: elapsed)]
        case .scrolling:
            guard delta != .zero else { return [] }
            return [.scroll(dx: delta.dx, dy: delta.dy, phase: .changed)]
        case .pinching:
            return pinchSteps(spread: Self.spread(of: touches))
        case .swiping(fired: false):
            return swipeIfReached(centroid: centroid, fingers: touches.count)
        case .swiping(fired: true):
            return []
        }
    }

    // MARK: Decisions

    private mutating func decide(
        _ touches: [RemoteTrackpadTouch],
        centroid: CGPoint,
        elapsed: Duration
    ) -> [RemoteTrackpadGesture] {
        let travel = Self.distance(centroid, baselineCentroid)
        maxMovement = max(maxMovement, travel)
        switch touches.count {
        case 1:
            guard travel > configuration.tapMaxMovement else { return [] }
            // Moving after the finger count changed would jump the pointer; only the first finger may point.
            guard peakFingers == 1 else {
                mode = .ignoring
                return []
            }
            let vector = CGVector(dx: centroid.x - baselineCentroid.x, dy: centroid.y - baselineCentroid.y)
            if isDragCandidate {
                mode = .dragging
                return [.dragBegan, pointer(vector, elapsed: elapsed)]
            }
            mode = .pointing
            return [pointer(vector, elapsed: elapsed)]
        case 2:
            let spread = Self.spread(of: touches)
            let spreadChange = abs(spread - pinchBaseline)
            if pinchBaseline > 0, spreadChange > travel,
               spread / pinchBaseline >= configuration.pinchStepRatio
                || spread / pinchBaseline <= 1 / configuration.pinchStepRatio {
                mode = .pinching
                return pinchSteps(spread: spread)
            }
            guard travel > configuration.tapMaxMovement else { return [] }
            mode = .scrolling
            return [.scroll(
                dx: centroid.x - baselineCentroid.x,
                dy: centroid.y - baselineCentroid.y,
                phase: .began
            )]
        case 3, 4:
            mode = .swiping(fired: false)
            return swipeIfReached(centroid: centroid, fingers: touches.count)
        default:
            mode = .ignoring
            return []
        }
    }

    private mutating func swipeIfReached(centroid: CGPoint, fingers: Int) -> [RemoteTrackpadGesture] {
        let dx = centroid.x - baselineCentroid.x
        let dy = centroid.y - baselineCentroid.y
        guard max(abs(dx), abs(dy)) >= configuration.swipeThreshold else { return [] }
        mode = .swiping(fired: true)
        let direction: RemoteTrackpadGesture.Direction = abs(dx) > abs(dy)
            ? (dx > 0 ? .right : .left)
            : (dy > 0 ? .down : .up)
        return [.swipe(fingers: fingers, direction: direction)]
    }

    private mutating func pinchSteps(spread: Double) -> [RemoteTrackpadGesture] {
        guard pinchBaseline > 0, spread > 0 else { return [] }
        var output: [RemoteTrackpadGesture] = []
        while spread / pinchBaseline >= configuration.pinchStepRatio {
            pinchBaseline *= configuration.pinchStepRatio
            output.append(.pinch(step: 1))
        }
        while spread / pinchBaseline <= 1 / configuration.pinchStepRatio {
            pinchBaseline /= configuration.pinchStepRatio
            output.append(.pinch(step: -1))
        }
        return output
    }

    private func pointer(_ vector: CGVector, elapsed: Duration) -> RemoteTrackpadGesture {
        let accelerated = RemoteTrackpadPointerAcceleration.accelerated(dx: vector.dx, dy: vector.dy, elapsed: elapsed)
        return .pointer(dx: accelerated.dx, dy: accelerated.dy)
    }

    // MARK: Helpers

    private func endCurrentMode() -> [RemoteTrackpadGesture] {
        switch mode {
        case .dragging: [.dragEnded]
        case .scrolling: [.scroll(dx: 0, dy: 0, phase: .ended)]
        case .idle, .undecided, .pointing, .pinching, .swiping, .ignoring: []
        }
    }

    private mutating func resetSequence() {
        mode = .idle
        fingerIDs = []
        peakFingers = 0
        maxMovement = 0
        isDragCandidate = false
    }

    private static func centroid(of touches: [RemoteTrackpadTouch]) -> CGPoint {
        guard touches.isEmpty == false else { return .zero }
        let count = Double(touches.count)
        return CGPoint(
            x: touches.reduce(0) { $0 + $1.location.x } / count,
            y: touches.reduce(0) { $0 + $1.location.y } / count
        )
    }

    /// Mean distance from the centroid; for two fingers this is half their separation.
    private static func spread(of touches: [RemoteTrackpadTouch]) -> Double {
        guard touches.count >= 2 else { return 0 }
        let center = centroid(of: touches)
        return touches.reduce(0) { $0 + distance($1.location, center) } / Double(touches.count)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }
}
