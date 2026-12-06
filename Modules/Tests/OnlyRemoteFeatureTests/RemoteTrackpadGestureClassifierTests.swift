import CoreGraphics
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteTrackpadGestureClassifierTests {
    private func t(_ ms: Int) -> Duration { .milliseconds(ms) }
    private func touch(_ id: Int, _ x: Double, _ y: Double) -> RemoteTrackpadTouch {
        .init(id: id, location: .init(x: x, y: y))
    }

    /// Completes a one-finger tap at (x, y) that lands at `down` and lifts at `up`.
    private func tap(
        _ classifier: inout RemoteTrackpadGestureClassifier,
        id: Int,
        at x: Double = 10,
        _ y: Double = 10,
        down: Int,
        up: Int
    ) -> [RemoteTrackpadGesture] {
        _ = classifier.touchesChanged([touch(id, x, y)], at: t(down))
        return classifier.touchesChanged([], at: t(up))
    }

    // MARK: One finger

    @Test func quickOneFingerTapClicks() {
        var c = RemoteTrackpadGestureClassifier()
        #expect(c.touchesChanged([touch(1, 10, 10)], at: t(0)).isEmpty)
        #expect(c.touchesChanged([], at: t(100)) == [.tap(fingers: 1, count: 1)])
    }

    @Test func smallJitterStillCountsAsTap() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 10, 10)], at: t(0))
        #expect(c.touchesChanged([touch(1, 15, 12)], at: t(40)).isEmpty)
        #expect(c.touchesChanged([], at: t(100)) == [.tap(fingers: 1, count: 1)])
    }

    @Test func longPressWithoutMovementIsNotATap() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 10, 10)], at: t(0))
        #expect(c.touchesChanged([], at: t(400)).isEmpty)
    }

    @Test func secondTapInWindowIsDoubleClickAndThirdIsTripleClick() {
        var c = RemoteTrackpadGestureClassifier()
        #expect(tap(&c, id: 1, down: 0, up: 80) == [.tap(fingers: 1, count: 1)])
        #expect(tap(&c, id: 2, at: 12, 11, down: 200, up: 260) == [.tap(fingers: 1, count: 2)])
        #expect(tap(&c, id: 3, down: 400, up: 450) == [.tap(fingers: 1, count: 3)])
        #expect(tap(&c, id: 4, down: 600, up: 650) == [.tap(fingers: 1, count: 1)])
    }

    @Test func tapsOutsideTheIntervalOrRadiusStartOver() {
        var c = RemoteTrackpadGestureClassifier()
        _ = tap(&c, id: 1, down: 0, up: 80)
        #expect(tap(&c, id: 2, down: 500, up: 560) == [.tap(fingers: 1, count: 1)])
        #expect(tap(&c, id: 3, at: 200, 200, down: 600, up: 650) == [.tap(fingers: 1, count: 1)])
    }

    @Test func movingOneFingerMovesPointerWithAcceleration() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0)], at: t(0))
        let first = c.touchesChanged([touch(1, 20, 0)], at: t(100))
        let expectedFirst = RemoteTrackpadPointerAcceleration.accelerated(dx: 20, dy: 0, elapsed: t(100))
        #expect(first == [.pointer(dx: expectedFirst.dx, dy: expectedFirst.dy)])

        let second = c.touchesChanged([touch(1, 30, -5)], at: t(116))
        let expectedSecond = RemoteTrackpadPointerAcceleration.accelerated(dx: 10, dy: -5, elapsed: t(16))
        #expect(second == [.pointer(dx: expectedSecond.dx, dy: expectedSecond.dy)])

        #expect(c.touchesChanged([touch(1, 30, -5)], at: t(130)).isEmpty)
        #expect(c.touchesChanged([], at: t(150)).isEmpty)
    }

    @Test func pointingDoesNotLeaveATapBehind() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0)], at: t(0))
        _ = c.touchesChanged([touch(1, 40, 0)], at: t(50))
        _ = c.touchesChanged([], at: t(80))
        // A quick tap right after pointing is a fresh single click, not a double click or drag.
        #expect(tap(&c, id: 2, at: 40, 0, down: 120, up: 160) == [.tap(fingers: 1, count: 1)])
    }

    // MARK: Tap and drag

    @Test func tapThenHoldAndMoveDrags() {
        var c = RemoteTrackpadGestureClassifier()
        _ = tap(&c, id: 1, down: 0, up: 80)
        #expect(c.touchesChanged([touch(2, 10, 10)], at: t(200)).isEmpty)
        let out = c.touchesChanged([touch(2, 40, 10)], at: t(260))
        let accelerated = RemoteTrackpadPointerAcceleration.accelerated(dx: 30, dy: 0, elapsed: t(60))
        #expect(out == [.dragBegan, .pointer(dx: accelerated.dx, dy: accelerated.dy)])
        let next = c.touchesChanged([touch(2, 50, 10)], at: t(276))
        guard case let .pointer(dx, dy)? = next.first, next.count == 1 else {
            Issue.record("Dragging must keep emitting pointer deltas")
            return
        }
        #expect(dx > 0 && dy == 0)
        #expect(c.touchesChanged([], at: t(300)) == [.dragEnded])
    }

    @Test func cancelEndsDragAndForgetsTheLastTap() {
        var c = RemoteTrackpadGestureClassifier()
        _ = tap(&c, id: 1, down: 0, up: 80)
        _ = c.touchesChanged([touch(2, 10, 10)], at: t(200))
        _ = c.touchesChanged([touch(2, 40, 10)], at: t(260))
        #expect(c.cancel() == [.dragEnded])
        #expect(c.cancel().isEmpty)
        #expect(tap(&c, id: 3, down: 300, up: 340) == [.tap(fingers: 1, count: 1)])
    }

    // MARK: Two fingers

    @Test func twoFingerTapIsRightClick() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0), touch(2, 40, 0)], at: t(0))
        #expect(c.touchesChanged([], at: t(120)) == [.tap(fingers: 2, count: 1)])
    }

    @Test func staggeredTwoFingerTapIsStillRightClick() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0)], at: t(0))
        // The second finger shifts the centroid by 20 points; that must not read as movement.
        #expect(c.touchesChanged([touch(1, 0, 0), touch(2, 40, 0)], at: t(30)).isEmpty)
        #expect(c.touchesChanged([touch(2, 40, 0)], at: t(100)).isEmpty)
        #expect(c.touchesChanged([], at: t(120)) == [.tap(fingers: 2, count: 1)])
    }

    @Test func lateSecondContactDuringATapIsStillALeftClick() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0)], at: t(0))
        // A thumb or palm brushes the screen well after the tapping finger landed.
        _ = c.touchesChanged([touch(1, 0, 0), touch(2, 40, 0)], at: t(160))
        #expect(c.touchesChanged([], at: t(200)) == [.tap(fingers: 1, count: 1)])
    }

    @Test func farApartContactsAreNotARightClick() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0), touch(2, 300, 200)], at: t(0))
        #expect(c.touchesChanged([], at: t(120)) == [.tap(fingers: 1, count: 1)])
    }

    @Test func twoFingerPanScrollsWithPhases() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0), touch(2, 40, 0)], at: t(0))
        #expect(c.touchesChanged([touch(1, 0, 20), touch(2, 40, 20)], at: t(50)) == [.scroll(dx: 0, dy: 20, phase: .began)])
        #expect(c.touchesChanged([touch(1, 0, 30), touch(2, 40, 30)], at: t(70)) == [.scroll(dx: 0, dy: 10, phase: .changed)])
        #expect(c.touchesChanged([touch(1, 5, 30), touch(2, 45, 30)], at: t(80)) == [.scroll(dx: 5, dy: 0, phase: .changed)])
        #expect(c.touchesChanged([], at: t(90)) == [.scroll(dx: 0, dy: 0, phase: .ended)])
    }

    @Test func pinchOutZoomsInOnce() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 100, 100), touch(2, 200, 100)], at: t(0))
        #expect(c.touchesChanged([touch(1, 90, 100), touch(2, 210, 100)], at: t(50)) == [.pinch(step: 1)])
        #expect(c.touchesChanged([touch(1, 89, 100), touch(2, 211, 100)], at: t(60)).isEmpty)
    }

    @Test func pinchInZoomsOut() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 90, 100), touch(2, 210, 100)], at: t(0))
        #expect(c.touchesChanged([touch(1, 100, 100), touch(2, 200, 100)], at: t(50)) == [.pinch(step: -1)])
    }

    @Test func largePinchEmitsOneStepPerCrossing() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 100, 100), touch(2, 200, 100)], at: t(0))
        // Spread 50 -> 70 crosses 1.18 twice (50 * 1.18 = 59, 59 * 1.18 = 69.6).
        #expect(c.touchesChanged([touch(1, 80, 100), touch(2, 220, 100)], at: t(50)) == [.pinch(step: 1), .pinch(step: 1)])
    }

    @Test func pinchLocksOutScrolling() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 100, 100), touch(2, 200, 100)], at: t(0))
        _ = c.touchesChanged([touch(1, 90, 100), touch(2, 210, 100)], at: t(50))
        #expect(c.touchesChanged([touch(1, 90, 160), touch(2, 210, 160)], at: t(80)).isEmpty)
        #expect(c.touchesChanged([], at: t(100)).isEmpty)
    }

    @Test func scrollLocksOutPinching() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 100, 100), touch(2, 200, 100)], at: t(0))
        _ = c.touchesChanged([touch(1, 100, 130), touch(2, 200, 130)], at: t(50))
        // Spreading the fingers while scrolling only reports the (unchanged) centroid, never a pinch.
        #expect(c.touchesChanged([touch(1, 70, 130), touch(2, 230, 130)], at: t(80)).isEmpty)
    }

    // MARK: Three and four fingers

    @Test func fourFingerSwipeUpFiresOnce() {
        var c = RemoteTrackpadGestureClassifier()
        let fingers = 0..<4
        _ = c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 200) }, at: t(0))
        #expect(c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 100) }, at: t(80))
            == [.swipe(fingers: 4, direction: .up)])
        #expect(c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 0) }, at: t(120)).isEmpty)
        #expect(c.touchesChanged([], at: t(150)).isEmpty)
    }

    @Test func threeFingerMoveDragsWithTheLeftButton() {
        var c = RemoteTrackpadGestureClassifier()
        let fingers = 0..<3
        _ = c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 200) }, at: t(0))
        // Movement before the drag delay does not press the button yet.
        #expect(c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 180) }, at: t(50)).isEmpty)
        let began = c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 160) }, at: t(120))
        #expect(began.first == .dragBegan)
        #expect(began.count == 2)
        let moved = c.touchesChanged(fingers.map { touch($0, Double($0) * 30 + 20, 160) }, at: t(140))
        guard case let .pointer(dx, dy)? = moved.first else {
            Issue.record("Expected a pointer move, got \(moved)")
            return
        }
        #expect(dx > 0 && dy == 0)
        #expect(c.touchesChanged([], at: t(200)) == [.dragEnded])
    }

    @Test func liftingOneOfThreeDraggingFingersEndsTheDrag() {
        var c = RemoteTrackpadGestureClassifier()
        let fingers = 0..<3
        _ = c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 200) }, at: t(0))
        _ = c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 150) }, at: t(120))
        #expect(c.touchesChanged([touch(0, 0, 150), touch(1, 30, 150)], at: t(400)) == [.dragEnded])
        #expect(c.touchesChanged([], at: t(420)).isEmpty)
    }

    @Test func fourthFingerLandingDuringThreeFingerDragBecomesASwipe() {
        var c = RemoteTrackpadGestureClassifier()
        let three = (0..<3).map { touch($0, Double($0) * 30, 200) }
        _ = c.touchesChanged(three, at: t(0))
        _ = c.touchesChanged(three.map { touch($0.id, $0.location.x, 185) }, at: t(110))
        let four = (0..<4).map { touch($0, Double($0) * 30, 185) }
        #expect(c.touchesChanged(four, at: t(150)) == [.dragEnded])
        #expect(c.touchesChanged(four.map { touch($0.id, $0.location.x, 100) }, at: t(200))
            == [.swipe(fingers: 4, direction: .up)])
    }

    @Test(arguments: [
        (CGVector(dx: 0, dy: -100), RemoteTrackpadGesture.Direction.up),
        (CGVector(dx: 0, dy: 100), .down),
        (CGVector(dx: -100, dy: 10), .left),
        (CGVector(dx: 100, dy: -10), .right),
    ])
    func multiFingerSwipeDirections(translation: CGVector, direction: RemoteTrackpadGesture.Direction) {
        for fingers in [4] {
            var c = RemoteTrackpadGestureClassifier()
            let start = (0..<fingers).map { touch($0, 100 + Double($0) * 30, 300) }
            let end = (0..<fingers).map {
                touch($0, 100 + Double($0) * 30 + translation.dx, 300 + translation.dy)
            }
            _ = c.touchesChanged(start, at: t(0))
            #expect(c.touchesChanged(end, at: t(80)) == [.swipe(fingers: fingers, direction: direction)])
        }
    }

    @Test func shortSwipeBelowThresholdDoesNothing() {
        var c = RemoteTrackpadGestureClassifier()
        let fingers = 0..<4
        _ = c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 200) }, at: t(0))
        #expect(c.touchesChanged(fingers.map { touch($0, Double($0) * 30, 170) }, at: t(80)).isEmpty)
        #expect(c.touchesChanged([], at: t(120)).isEmpty)
    }

    @Test func fiveFingerSwipeActsLikeFour() {
        var c = RemoteTrackpadGestureClassifier()
        let start = (0..<5).map { touch($0, Double($0) * 20, 200) }
        let end = (0..<5).map { touch($0, Double($0) * 20, 0) }
        _ = c.touchesChanged(start, at: t(0))
        #expect(c.touchesChanged(end, at: t(80)) == [.swipe(fingers: 5, direction: .up)])
        #expect(c.touchesChanged([], at: t(100)).isEmpty)
    }

    @Test func sixFingersAreIgnored() {
        var c = RemoteTrackpadGestureClassifier()
        let start = (0..<6).map { touch($0, Double($0) * 20, 200) }
        let end = (0..<6).map { touch($0, Double($0) * 20, 0) }
        _ = c.touchesChanged(start, at: t(0))
        #expect(c.touchesChanged(end, at: t(80)).isEmpty)
        #expect(c.touchesChanged([], at: t(100)).isEmpty)
    }

    @Test func cancelledSwipeWithSmallTravelIsStillRescued() {
        var c = RemoteTrackpadGestureClassifier()
        let start = (0..<4).map { touch($0, Double($0) * 30, 300) }
        _ = c.touchesChanged(start, at: t(0))
        #expect(c.cancel(lastTouches: start.map { touch($0.id, $0.location.x, 285) })
            == [.swipe(fingers: 4, direction: .up)])
    }

    // MARK: Finger count changes

    @Test func liftingOneFingerEndsScrollAndIgnoresTheRest() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0), touch(2, 40, 0)], at: t(0))
        _ = c.touchesChanged([touch(1, 0, 20), touch(2, 40, 20)], at: t(50))
        #expect(c.touchesChanged([touch(1, 0, 20)], at: t(60)) == [.scroll(dx: 0, dy: 0, phase: .ended)])
        #expect(c.touchesChanged([touch(1, 50, 80)], at: t(80)).isEmpty)
        #expect(c.touchesChanged([], at: t(100)).isEmpty)
        // The next sequence works normally again.
        #expect(tap(&c, id: 3, down: 600, up: 650) == [.tap(fingers: 1, count: 1)])
    }

    @Test func addingAFingerEndsDrag() {
        var c = RemoteTrackpadGestureClassifier()
        _ = tap(&c, id: 1, down: 0, up: 80)
        _ = c.touchesChanged([touch(2, 10, 10)], at: t(200))
        _ = c.touchesChanged([touch(2, 40, 10)], at: t(260))
        #expect(c.touchesChanged([touch(2, 40, 10), touch(3, 80, 10)], at: t(280)) == [.dragEnded])
        #expect(c.touchesChanged([touch(2, 60, 30), touch(3, 100, 30)], at: t(300)).isEmpty)
        #expect(c.touchesChanged([], at: t(320)).isEmpty)
    }

    @Test func addingAFingerAfterTheSettleWindowStopsThePointer() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0)], at: t(0))
        _ = c.touchesChanged([touch(1, 40, 0)], at: t(200))
        #expect(c.touchesChanged([touch(1, 40, 0), touch(2, 80, 0)], at: t(300)).isEmpty)
        #expect(c.touchesChanged([touch(1, 40, 40), touch(2, 80, 40)], at: t(320)).isEmpty)
    }

    // MARK: System-cancelled four- and five-finger touches (iPadOS)

    @Test func cancelledFourFingerSwipeIsRescuedFromTheFinalPositions() {
        var c = RemoteTrackpadGestureClassifier()
        let start = (0..<4).map { touch($0, Double($0) * 30, 300) }
        _ = c.touchesChanged(start, at: t(0))
        // No movement reached the app; the cancelled touches report where the fingers ended up.
        let last = start.map { touch($0.id, $0.location.x - 40, 300) }
        #expect(c.cancel(lastTouches: last) == [.swipe(fingers: 4, direction: .left)])
    }

    @Test func cancelledFiveFingerSwipeUpOpensMissionControl() {
        var c = RemoteTrackpadGestureClassifier()
        let start = (0..<5).map { touch($0, Double($0) * 30, 300) }
        _ = c.touchesChanged(start, at: t(0))
        #expect(c.cancel(lastTouches: start.map { touch($0.id, $0.location.x, 260) })
            == [.swipe(fingers: 4, direction: .up)])
    }

    @Test func cancelledFourFingerTouchWithoutTravelDoesNothing() {
        var c = RemoteTrackpadGestureClassifier()
        let start = (0..<4).map { touch($0, Double($0) * 30, 300) }
        _ = c.touchesChanged(start, at: t(0))
        #expect(c.cancel(lastTouches: start.map { touch($0.id, $0.location.x + 5, 300) }).isEmpty)
    }

    @Test func cancelAfterAFiredSwipeDoesNotFireAgain() {
        var c = RemoteTrackpadGestureClassifier()
        let start = (0..<4).map { touch($0, Double($0) * 30, 300) }
        _ = c.touchesChanged(start, at: t(0))
        _ = c.touchesChanged(start.map { touch($0.id, $0.location.x, 200) }, at: t(60))
        #expect(c.cancel(lastTouches: start.map { touch($0.id, $0.location.x, 150) }).isEmpty)
    }

    @Test func cancelledThreeFingerTouchIsNotRescued() {
        var c = RemoteTrackpadGestureClassifier()
        let start = (0..<3).map { touch($0, Double($0) * 30, 300) }
        _ = c.touchesChanged(start, at: t(0))
        #expect(c.cancel(lastTouches: start.map { touch($0.id, $0.location.x, 200) }).isEmpty)
    }

    // MARK: Gesture options

    private func classifier(_ options: RemoteTrackpadGestureOptions) -> RemoteTrackpadGestureClassifier {
        var configuration = RemoteTrackpadGestureClassifier.Configuration()
        configuration.gestures = options
        return RemoteTrackpadGestureClassifier(configuration: configuration)
    }

    @Test func pinchTurnedOffScrollsInstead() {
        var c = classifier(.init(pinchToZoom: false))
        _ = c.touchesChanged([touch(1, 100, 100), touch(2, 140, 100)], at: t(0))
        let output = c.touchesChanged([touch(1, 70, 130), touch(2, 170, 130)], at: t(40))
        #expect(output.allSatisfy { if case .pinch = $0 { false } else { true } })
        #expect(output == [.scroll(dx: 0, dy: 30, phase: .began)])
    }

    @Test func threeFingerDragTurnedOffDoesNothingButFourFingersStillSwipe() {
        var c = classifier(.init(threeFingerDrag: false))
        let three = (0..<3).map { touch($0, Double($0) * 30, 200) }
        _ = c.touchesChanged(three, at: t(0))
        #expect(c.touchesChanged(three.map { touch($0.id, $0.location.x, 150) }, at: t(150)).isEmpty)
        let four = (0..<4).map { touch($0, Double($0) * 30, 150) }
        _ = c.touchesChanged(four, at: t(180))
        #expect(c.touchesChanged(four.map { touch($0.id, $0.location.x, 80) }, at: t(220))
            == [.swipe(fingers: 4, direction: .up)])
        #expect(c.touchesChanged([], at: t(260)).isEmpty)
    }

    @Test func fourFingerGesturesTurnedOffNeverSwipeOrRescue() {
        var c = classifier(.init(fourFingerGestures: false))
        let four = (0..<4).map { touch($0, Double($0) * 30, 300) }
        _ = c.touchesChanged(four, at: t(0))
        #expect(c.touchesChanged(four.map { touch($0.id, $0.location.x, 200) }, at: t(60)).isEmpty)
        #expect(c.cancel(lastTouches: four.map { touch($0.id, $0.location.x, 150) }).isEmpty)
    }

    // MARK: Staggered landing (fingers touch down a few milliseconds apart)

    @Test func lateSecondFingerTurnsAPointerStartIntoAScroll() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0)], at: t(0))
        // The first finger already slid far enough to start pointing.
        #expect(c.touchesChanged([touch(1, 0, 20)], at: t(30)).isEmpty == false)
        #expect(c.touchesChanged([touch(1, 0, 20), touch(2, 40, 20)], at: t(60)).isEmpty)
        #expect(c.touchesChanged([touch(1, 0, 50), touch(2, 40, 50)], at: t(90))
            == [.scroll(dx: 0, dy: 30, phase: .began)])
        #expect(c.touchesChanged([], at: t(120)) == [.scroll(dx: 0, dy: 0, phase: .ended)])
    }

    @Test func staggeredThreeFingerLandingStillDrags() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 200)], at: t(0))
        _ = c.touchesChanged([touch(1, 0, 185)], at: t(20))
        _ = c.touchesChanged([touch(1, 0, 180), touch(2, 40, 200)], at: t(40))
        _ = c.touchesChanged([touch(1, 0, 165), touch(2, 40, 185)], at: t(60))
        #expect(c.touchesChanged([touch(1, 0, 165), touch(2, 40, 185), touch(3, 80, 200)], at: t(80))
            == [.scroll(dx: 0, dy: 0, phase: .ended)])
        #expect(c.touchesChanged([touch(1, 0, 80), touch(2, 40, 100), touch(3, 80, 110)], at: t(140)).first
            == .dragBegan)
        #expect(c.touchesChanged([], at: t(200)) == [.dragEnded])
    }

    @Test func staggeredFourFingerSwipeFiresWithFourFingers() {
        var c = RemoteTrackpadGestureClassifier()
        let landed = (1...3).map { touch($0, Double($0) * 40, 100) }
        _ = c.touchesChanged(landed, at: t(0))
        _ = c.touchesChanged(landed.map { touch($0.id, $0.location.x + 5, 100) }, at: t(20))
        let four = (1...4).map { touch($0, Double($0) * 40 + 5, 100) }
        _ = c.touchesChanged(four, at: t(40))
        #expect(c.touchesChanged(four.map { touch($0.id, $0.location.x - 90, 100) }, at: t(100))
            == [.swipe(fingers: 4, direction: .left)])
    }

    @Test func remainingFingerAfterTwoFingerTouchDoesNotJumpThePointer() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0), touch(2, 40, 0)], at: t(0))
        #expect(c.touchesChanged([touch(1, 0, 0)], at: t(30)).isEmpty)
        #expect(c.touchesChanged([touch(1, 60, 0)], at: t(60)).isEmpty)
        #expect(c.touchesChanged([], at: t(400)).isEmpty)
    }

    @Test func cancelEndsScroll() {
        var c = RemoteTrackpadGestureClassifier()
        _ = c.touchesChanged([touch(1, 0, 0), touch(2, 40, 0)], at: t(0))
        _ = c.touchesChanged([touch(1, 0, 20), touch(2, 40, 20)], at: t(50))
        #expect(c.cancel() == [.scroll(dx: 0, dy: 0, phase: .ended)])
    }
}

struct RemoteTrackpadPointerAccelerationTests {
    @Test func slowMovementIsUnaccelerated() {
        let result = RemoteTrackpadPointerAcceleration.accelerated(dx: -3, dy: 4, elapsed: .milliseconds(100))
        #expect(result.dx == -3)
        #expect(result.dy == 4)
    }

    @Test func fastMovementCapsAtTwoAndAHalf() {
        let result = RemoteTrackpadPointerAcceleration.accelerated(dx: 100, dy: 0, elapsed: .milliseconds(10))
        #expect(result.dx == 250)
        #expect(result.dy == 0)
    }

    @Test func gainRampsLinearlyBetweenThresholds() {
        // 5.5 points in 10 ms is 550 pt/s, halfway along the ramp: gain 1.75.
        let result = RemoteTrackpadPointerAcceleration.accelerated(dx: 5.5, dy: 0, elapsed: .milliseconds(10))
        #expect(abs(result.dx - 9.625) < 1e-9)
    }

    @Test func gainIncreasesMonotonicallyWithSpeed() {
        let gains = [5.0, 2.0, 1.0, 0.5].map {
            RemoteTrackpadPointerAcceleration.accelerated(dx: 1, dy: 0, elapsed: .milliseconds($0)).dx
        }
        #expect(gains == gains.sorted())
    }

    @Test func zeroElapsedTimeStaysFinite() {
        let result = RemoteTrackpadPointerAcceleration.accelerated(dx: 1, dy: 1, elapsed: .zero)
        #expect(result.dx.isFinite && result.dy.isFinite)
        #expect(result.dx == 2.5)
    }
}
