import CoreGraphics
import RemoteCore
import Testing
@testable import AppFeature

struct RemoteTrackpadInputPlanTests {
    let main = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let side = CGRect(x: 1000, y: 0, width: 500, height: 400)

    private func plan(
        _ event: RemoteTrackpadEvent,
        _ state: inout RemoteTrackpadInputState,
        displays: [CGRect]? = nil
    ) -> [RemoteSyntheticInput] {
        RemoteTrackpadInputPlan.plan(event, state: &state, displayBounds: displays ?? [main])
    }

    // MARK: Pointer

    @Test func moveScalesByPointerScale() {
        var state = RemoteTrackpadInputState(cursor: CGPoint(x: 100, y: 100))
        let inputs = plan(.move(dx: 10, dy: -5), &state)
        let expected = CGPoint(
            x: 100 + 10 * RemoteTrackpadInputPlan.pointerScale,
            y: 100 - 5 * RemoteTrackpadInputPlan.pointerScale
        )
        #expect(state.cursor == expected)
        #expect(inputs == [.mouseMove(to: expected, dragging: nil)])
    }

    @Test func moveClampsToNearestDisplay() {
        var state = RemoteTrackpadInputState(cursor: CGPoint(x: 990, y: 790))
        let inputs = plan(.move(dx: 100, dy: 100), &state, displays: [main, side])
        #expect(state.cursor == CGPoint(x: 999, y: 799))
        #expect(inputs == [.mouseMove(to: state.cursor, dragging: nil)])
    }

    @Test func moveCrossesOntoAdjacentDisplay() {
        var state = RemoteTrackpadInputState(cursor: CGPoint(x: 990, y: 100))
        _ = plan(.move(dx: 50, dy: 0), &state, displays: [main, side])
        #expect(state.cursor == CGPoint(x: 990 + 50 * RemoteTrackpadInputPlan.pointerScale, y: 100))
        #expect(side.contains(state.cursor))
    }

    @Test func moveIntoTheGapBelowASmallerDisplayClampsToTheClosestEdge() {
        // (1400, 604) is right of the main display and below the side display; the side display is closer.
        var state = RemoteTrackpadInputState(cursor: CGPoint(x: 1400, y: 380))
        _ = plan(.move(dx: 0, dy: 140), &state, displays: [main, side])
        #expect(state.cursor == CGPoint(x: 1400, y: 399))
    }

    @Test func clampWithoutDisplaysLeavesPointUnchanged() {
        let point = CGPoint(x: -50, y: 9_999)
        #expect(RemoteTrackpadInputPlan.clamp(point, to: []) == point)
    }

    @Test func moveWhileLeftHeldDrags() {
        var state = RemoteTrackpadInputState(cursor: .init(x: 10, y: 10), heldButtons: [.left])
        let inputs = plan(.move(dx: 1, dy: 0), &state)
        #expect(inputs == [.mouseMove(to: CGPoint(x: 10 + RemoteTrackpadInputPlan.pointerScale, y: 10), dragging: .left)])
    }

    @Test func moveWhileOnlyRightHeldDragsRight() {
        var state = RemoteTrackpadInputState(cursor: .init(x: 10, y: 10), heldButtons: [.right])
        #expect(plan(.move(dx: 0, dy: 0), &state) == [.mouseMove(to: CGPoint(x: 10, y: 10), dragging: .right)])
    }

    // MARK: Buttons

    @Test(arguments: [1, 2, 3])
    func clickCarriesClickState(count: Int) {
        var state = RemoteTrackpadInputState(cursor: .init(x: 5, y: 5))
        let inputs = plan(.click(button: .left, count: count), &state)
        #expect(inputs == [
            .mouseButton(.left, isDown: true, at: .init(x: 5, y: 5), clickState: count),
            .mouseButton(.left, isDown: false, at: .init(x: 5, y: 5), clickState: count),
        ])
        #expect(state.heldButtons.isEmpty)
    }

    @Test func rightClickPressesAndReleasesRightButton() {
        var state = RemoteTrackpadInputState(cursor: .init(x: 7, y: 8))
        #expect(plan(.click(button: .right, count: 1), &state) == [
            .mouseButton(.right, isDown: true, at: .init(x: 7, y: 8), clickState: 1),
            .mouseButton(.right, isDown: false, at: .init(x: 7, y: 8), clickState: 1),
        ])
    }

    @Test func buttonDownIsIdempotentAndUpOnlyReleasesHeldButtons() {
        var state = RemoteTrackpadInputState(cursor: .zero)
        #expect(plan(.buttonDown(.left), &state) == [.mouseButton(.left, isDown: true, at: .zero, clickState: 1)])
        #expect(plan(.buttonDown(.left), &state).isEmpty)
        #expect(state.heldButtons == [.left])
        #expect(plan(.buttonUp(.right), &state).isEmpty)
        #expect(plan(.buttonUp(.left), &state) == [.mouseButton(.left, isDown: false, at: .zero, clickState: 1)])
        #expect(plan(.buttonUp(.left), &state).isEmpty)
        #expect(state.heldButtons.isEmpty)
    }

    @Test func dragSequenceReleasesAtTheFinalCursor() {
        var state = RemoteTrackpadInputState(cursor: CGPoint(x: 100, y: 100))
        _ = plan(.buttonDown(.left), &state)
        let move = plan(.move(dx: 10, dy: 0), &state)
        let end = CGPoint(x: 100 + 10 * RemoteTrackpadInputPlan.pointerScale, y: 100)
        #expect(move == [.mouseMove(to: end, dragging: .left)])
        #expect(plan(.buttonUp(.left), &state) == [.mouseButton(.left, isDown: false, at: end, clickState: 1)])
        #expect(plan(.move(dx: 1, dy: 0), &state).first == .mouseMove(
            to: CGPoint(x: end.x + RemoteTrackpadInputPlan.pointerScale, y: 100),
            dragging: nil
        ))
    }

    @Test func releaseAllLiftsEveryHeldButton() {
        var state = RemoteTrackpadInputState(cursor: CGPoint(x: 3, y: 4), heldButtons: [.right, .left])
        #expect(RemoteTrackpadInputPlan.releaseAll(state: &state) == [
            .mouseButton(.left, isDown: false, at: CGPoint(x: 3, y: 4), clickState: 1),
            .mouseButton(.right, isDown: false, at: CGPoint(x: 3, y: 4), clickState: 1),
        ])
        #expect(state.heldButtons.isEmpty)
        #expect(RemoteTrackpadInputPlan.releaseAll(state: &state).isEmpty)
    }

    @Test func releaseAllEndsActiveScrollOrMomentum() {
        var scrolling = RemoteTrackpadInputState(cursor: .zero)
        _ = plan(.scroll(dx: 0, dy: 4, phase: .began), &scrolling)
        #expect(RemoteTrackpadInputPlan.releaseAll(state: &scrolling) == [
            .scroll(dx: 0, dy: 0, scrollPhase: 4, momentumPhase: 0),
        ])
        #expect(scrolling.isScrollActive == false)

        var coasting = RemoteTrackpadInputState(cursor: .zero)
        _ = plan(.scroll(dx: 0, dy: 4, phase: .momentum), &coasting)
        #expect(RemoteTrackpadInputPlan.releaseAll(state: &coasting) == [
            .scroll(dx: 0, dy: 0, scrollPhase: 0, momentumPhase: 3),
        ])
        #expect(coasting.isMomentumActive == false)
    }

    // MARK: Scroll

    @Test func scrollPhasesMapToCGPhases() {
        var state = RemoteTrackpadInputState(cursor: .zero)
        #expect(plan(.scroll(dx: 0, dy: 3.4, phase: .began), &state) == [.scroll(dx: 0, dy: 3, scrollPhase: 1, momentumPhase: 0)])
        #expect(state.isScrollActive)
        #expect(plan(.scroll(dx: -1.6, dy: 2.5, phase: .changed), &state) == [.scroll(dx: -2, dy: 3, scrollPhase: 2, momentumPhase: 0)])
        #expect(plan(.scroll(dx: 0, dy: 0, phase: .ended), &state) == [.scroll(dx: 0, dy: 0, scrollPhase: 4, momentumPhase: 0)])
        #expect(state.isScrollActive == false)
    }

    @Test func momentumBeginsContinuesAndEnds() {
        var state = RemoteTrackpadInputState(cursor: .zero)
        _ = plan(.scroll(dx: 0, dy: 10, phase: .began), &state)
        _ = plan(.scroll(dx: 0, dy: 0, phase: .ended), &state)
        #expect(plan(.scroll(dx: 0, dy: 5, phase: .momentum), &state) == [.scroll(dx: 0, dy: 5, scrollPhase: 0, momentumPhase: 1)])
        #expect(state.isMomentumActive)
        #expect(plan(.scroll(dx: 0, dy: 4, phase: .momentum), &state) == [.scroll(dx: 0, dy: 4, scrollPhase: 0, momentumPhase: 2)])
        #expect(plan(.scroll(dx: 0, dy: 0, phase: .momentumEnded), &state) == [.scroll(dx: 0, dy: 0, scrollPhase: 0, momentumPhase: 3)])
        #expect(state.isMomentumActive == false)
        // A later momentum run starts over with the "begin" phase.
        #expect(plan(.scroll(dx: 0, dy: 1, phase: .momentum), &state) == [.scroll(dx: 0, dy: 1, scrollPhase: 0, momentumPhase: 1)])
    }

    @Test func newScrollInterruptsMomentum() {
        var state = RemoteTrackpadInputState(cursor: .zero)
        _ = plan(.scroll(dx: 0, dy: 5, phase: .momentum), &state)
        _ = plan(.scroll(dx: 0, dy: 1, phase: .began), &state)
        #expect(state.isMomentumActive == false)
        #expect(state.isScrollActive)
    }

    @Test func scrollDoesNotMoveTheCursor() {
        var state = RemoteTrackpadInputState(cursor: CGPoint(x: 50, y: 60))
        _ = plan(.scroll(dx: 100, dy: 100, phase: .began), &state)
        #expect(state.cursor == CGPoint(x: 50, y: 60))
    }

    // MARK: Keyboard and system gestures

    @Test func zoomStepsSendCommandEqualAndMinus() {
        var state = RemoteTrackpadInputState(cursor: .zero)
        #expect(plan(.zoom(step: 1), &state) == [.key(code: 24, flags: .maskCommand)])
        #expect(plan(.zoom(step: -1), &state) == [.key(code: 27, flags: .maskCommand)])
    }

    @Test(arguments: [
        (RemoteTrackpadSystemGesture.missionControl, RemoteSyntheticInput.openMissionControl(appExpose: false)),
        (.appExpose, .openMissionControl(appExpose: true)),
        (.previousSpace, .key(code: 123, flags: [.maskControl, .maskSecondaryFn])),
        (.nextSpace, .key(code: 124, flags: [.maskControl, .maskSecondaryFn])),
    ])
    func systemGestures(gesture: RemoteTrackpadSystemGesture, expected: RemoteSyntheticInput) {
        var state = RemoteTrackpadInputState(cursor: .zero)
        #expect(plan(.system(gesture), &state) == [expected])
    }
}
