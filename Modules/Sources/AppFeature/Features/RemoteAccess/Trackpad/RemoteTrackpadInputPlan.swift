import CoreGraphics
import Foundation
import RemoteCore

/// A platform-neutral description of one synthetic input event; the poster turns it into a CGEvent.
enum RemoteSyntheticInput: Equatable, Sendable {
    case mouseMove(to: CGPoint, dragging: RemoteTrackpadButton?)
    case mouseButton(RemoteTrackpadButton, isDown: Bool, at: CGPoint, clickState: Int)
    /// Pixel-unit scroll; `scrollPhase`/`momentumPhase` use the CGScrollPhase / CGMomentumScrollPhase raw values.
    case scroll(dx: Int32, dy: Int32, scrollPhase: Int64, momentumPhase: Int64)
    case key(code: CGKeyCode, flags: CGEventFlags)
    case openMissionControl(appExpose: Bool)
}

struct RemoteTrackpadInputState: Equatable, Sendable {
    var cursor: CGPoint
    var heldButtons: Set<RemoteTrackpadButton> = []
    var isScrollActive = false
    var isMomentumActive = false
}

enum RemoteTrackpadInputPlan {
    /// Pointer delta scale from iOS points to Mac points (tuned on device; starts at 1.6).
    static let pointerScale: Double = 1.6

    private static let keyEqual: CGKeyCode = 24
    private static let keyMinus: CGKeyCode = 27
    private static let keyLeftArrow: CGKeyCode = 123
    private static let keyRightArrow: CGKeyCode = 124

    static func plan(
        _ event: RemoteTrackpadEvent,
        state: inout RemoteTrackpadInputState,
        displayBounds: [CGRect]
    ) -> [RemoteSyntheticInput] {
        switch event {
        case let .move(dx, dy):
            let target = CGPoint(
                x: state.cursor.x + dx * pointerScale,
                y: state.cursor.y + dy * pointerScale
            )
            state.cursor = clamp(target, to: displayBounds)
            return [.mouseMove(to: state.cursor, dragging: draggingButton(state))]
        case let .click(button, count):
            return [
                .mouseButton(button, isDown: true, at: state.cursor, clickState: count),
                .mouseButton(button, isDown: false, at: state.cursor, clickState: count),
            ]
        case let .buttonDown(button):
            guard state.heldButtons.insert(button).inserted else { return [] }
            return [.mouseButton(button, isDown: true, at: state.cursor, clickState: 1)]
        case let .buttonUp(button):
            guard state.heldButtons.remove(button) != nil else { return [] }
            return [.mouseButton(button, isDown: false, at: state.cursor, clickState: 1)]
        case let .scroll(dx, dy, phase):
            return [planScroll(dx: dx, dy: dy, phase: phase, state: &state)]
        case let .zoom(step):
            return [.key(code: step > 0 ? keyEqual : keyMinus, flags: .maskCommand)]
        case let .system(gesture):
            switch gesture {
            case .missionControl: return [.openMissionControl(appExpose: false)]
            case .appExpose: return [.openMissionControl(appExpose: true)]
            case .previousSpace: return [.key(code: keyLeftArrow, flags: [.maskControl, .maskSecondaryFn])]
            case .nextSpace: return [.key(code: keyRightArrow, flags: [.maskControl, .maskSecondaryFn])]
            }
        }
    }

    /// Inputs that release every held button and end a scroll in progress. Clears the state.
    static func releaseAll(state: inout RemoteTrackpadInputState) -> [RemoteSyntheticInput] {
        var inputs: [RemoteSyntheticInput] = []
        for button in [RemoteTrackpadButton.left, .right] where state.heldButtons.contains(button) {
            inputs.append(.mouseButton(button, isDown: false, at: state.cursor, clickState: 1))
        }
        if state.isScrollActive {
            inputs.append(.scroll(dx: 0, dy: 0, scrollPhase: 4, momentumPhase: 0))
        } else if state.isMomentumActive {
            inputs.append(.scroll(dx: 0, dy: 0, scrollPhase: 0, momentumPhase: 3))
        }
        state.heldButtons.removeAll()
        state.isScrollActive = false
        state.isMomentumActive = false
        return inputs
    }

    /// Clamps `point` into the nearest of `displayBounds` (global CG coordinates, top-left origin).
    static func clamp(_ point: CGPoint, to displayBounds: [CGRect]) -> CGPoint {
        guard displayBounds.isEmpty == false else { return point }
        if displayBounds.contains(where: { $0.contains(point) }) { return point }
        var best = point
        var bestDistance = Double.infinity
        for rect in displayBounds where rect.isEmpty == false {
            let candidate = CGPoint(
                x: min(max(point.x, rect.minX), rect.maxX - 1),
                y: min(max(point.y, rect.minY), rect.maxY - 1)
            )
            let distance = hypot(candidate.x - point.x, candidate.y - point.y)
            if distance < bestDistance {
                bestDistance = distance
                best = candidate
            }
        }
        return best
    }

    private static func draggingButton(_ state: RemoteTrackpadInputState) -> RemoteTrackpadButton? {
        if state.heldButtons.contains(.left) { return .left }
        if state.heldButtons.contains(.right) { return .right }
        return nil
    }

    private static func planScroll(
        dx: Double,
        dy: Double,
        phase: RemoteTrackpadScrollPhase,
        state: inout RemoteTrackpadInputState
    ) -> RemoteSyntheticInput {
        let wheelX = Int32(dx.rounded())
        let wheelY = Int32(dy.rounded())
        switch phase {
        case .began:
            state.isScrollActive = true
            state.isMomentumActive = false
            return .scroll(dx: wheelX, dy: wheelY, scrollPhase: 1, momentumPhase: 0)
        case .changed:
            state.isScrollActive = true
            return .scroll(dx: wheelX, dy: wheelY, scrollPhase: 2, momentumPhase: 0)
        case .ended:
            state.isScrollActive = false
            return .scroll(dx: wheelX, dy: wheelY, scrollPhase: 4, momentumPhase: 0)
        case .momentum:
            let momentumPhase: Int64 = state.isMomentumActive ? 2 : 1
            state.isMomentumActive = true
            return .scroll(dx: wheelX, dy: wheelY, scrollPhase: 0, momentumPhase: momentumPhase)
        case .momentumEnded:
            state.isMomentumActive = false
            return .scroll(dx: wheelX, dy: wheelY, scrollPhase: 0, momentumPhase: 3)
        }
    }
}
