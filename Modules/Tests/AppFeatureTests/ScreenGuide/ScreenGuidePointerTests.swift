import ApplicationServices
import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import AppFeature

/// How places become events. No test moves the real pointer: events are only made, never posted.
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuidePointerTests {
    private static let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
    private let clock = JumpingClock(maximumSleeps: 5000)
    private let mouse: FakeMouse
    private let isStopped = LockIsolated(false)
    /// 200 points to the right, 51 places.
    private let line = ScreenGuidePointerPath.places(through: [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100)], within: bounds)

    init() { mouse = FakeMouse(clock: clock) }

    private var pointer: ScreenGuidePointer { ScreenGuidePointer(pointing: mouse, clock: clock) }

    /// The whole of one stroke or click.
    private func run(
        _ body: @Sendable (ScreenGuidePointer, inout ScreenGuidePointer.Hand, @Sendable () -> Bool) async -> ScreenGuidePointerResult
    ) async -> ScreenGuidePointerResult {
        guard var hand = pointer.begin() else { return .userMoved }
        let mayGoOn: @Sendable () -> Bool = { [isStopped] in !isStopped.value }
        let result = await body(pointer, &hand, mayGoOn)
        guard result == .finished else { return result }
        return await pointer.finish(&hand, mayGoOn: mayGoOn)
    }

    private func draw(_ path: [CGPoint]? = nil) async -> ScreenGuidePointerResult {
        let path = path ?? line
        return await run { pointer, hand, mayGoOn in
            let reached = await pointer.reach(path[0], &hand, mayGoOn: mayGoOn)
            return reached == .finished ? await pointer.draw(path, &hand, mayGoOn: mayGoOn) : reached
        }
    }

    private func click(_ count: Int) async -> ScreenGuidePointerResult {
        let place = CGPoint(x: 50, y: 60)
        return await run { pointer, hand, mayGoOn in
            let reached = await pointer.reach(place, &hand, mayGoOn: mayGoOn)
            return reached == .finished ? await pointer.click(place, count: count, &hand, mayGoOn: mayGoOn) : reached
        }
    }

    // MARK: What is posted

    @Test func aStrokeIsMoveDownDragsUpAndBack() async {
        #expect(await draw() == .finished)
        let expected: [ScreenGuidePointerEvent] = [.move(line[0]), .down(line[0], count: 1)] + line.dropFirst().map { .drag($0) }
            + [.up(CGPoint(x: 300, y: 100), count: 1), .move(FakeMouse.start)]
        #expect(mouse.events == expected)
        // One event every 8 ms between pressing and releasing.
        let gaps = zip(mouse.times.dropFirst(), mouse.times.dropFirst(2)).map { $1 - $0 }.dropLast()
        #expect(gaps.allSatisfy { $0 == .milliseconds(8) })
    }

    @Test func aSinglePointIsADot() async {
        let place = CGPoint(x: 5, y: 6)
        #expect(await draw([place]) == .finished)
        #expect(mouse.events == [.move(place), .down(place, count: 1), .up(place, count: 1), .move(FakeMouse.start)])
    }

    @Test func aDoubleClickCounts() async {
        #expect(await click(2) == .finished)
        let place = CGPoint(x: 50, y: 60)
        #expect(mouse.events == [
            .move(place), .down(place, count: 1), .up(place, count: 1), .down(place, count: 2), .up(place, count: 2), .move(FakeMouse.start),
        ])
    }

    @Test func liveEventsUseOnlyTheMouse() throws {
        let place = CGPoint(x: 10, y: 20)
        let made: [(ScreenGuidePointerEvent, CGEventType, Int64)] = [
            (.move(place), .mouseMoved, 0), (.down(place, count: 2), .leftMouseDown, 2), (.drag(place), .leftMouseDragged, 1),
            (.up(place, count: 2), .leftMouseUp, 2),
        ]
        for (event, type, clicks) in made {
            let event = try #require(ScreenGuideMouse.make(event))
            #expect(event.type == type && event.location == place && event.flags == [])
            #expect(event.getIntegerValueField(.mouseEventClickState) == clicks)
            #expect(event.getIntegerValueField(.eventSourceUserData) == ScreenGuideMouse.tag)
        }
    }

    @Test func theWheelTurnsAtItsPlaceWithoutKeys() throws {
        let event = try #require(ScreenGuideMouse.make(.wheel(CGPoint(x: 10, y: 20), dy: -40)))
        #expect(event.type == .scrollWheel && event.location == CGPoint(x: 10, y: 20) && event.flags == [])
        #expect(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -40)
        #expect(event.getIntegerValueField(.eventSourceUserData) == ScreenGuideMouse.tag)
    }

    // MARK: The button is always released

    @Test(arguments: 1...20) func aStopIsFollowedByNoMoreThanTheRelease(events: Int) async {
        mouse.onPost { [isStopped] _, count in if count == events { isStopped.setValue(true) } }
        #expect(await draw() == .stopped)
        #expect(mouse.isReleased && mouse.events.count <= events + 1)
    }

    @Test(arguments: 1...6) func aStoppedDoubleClickIsReleased(events: Int) async {
        mouse.onPost { [isStopped] _, count in if count == events { isStopped.setValue(true) } }
        #expect(await click(2) == .stopped)
        #expect(mouse.isReleased && mouse.events.count <= events + 1)
    }

    @Test(arguments: [4, 20, 100, 300]) func aCancelledTaskReleases(milliseconds: Int) async {
        clock.schedule(at: .milliseconds(milliseconds)) { withUnsafeCurrentTask { $0?.cancel() } }
        // In a task of its own, so that the test itself is not cancelled.
        #expect(await Task { await draw() }.value == .stopped)
        #expect(mouse.isReleased && mouse.events.count < 45)
    }

    @Test func anEventThatCannotBePostedReleases() async {
        mouse.refuse { if case let .drag(place) = $0 { place.x > 200 } else { false } }
        #expect(await draw() == .failed)
        #expect(mouse.isReleased && mouse.presses == 1)
    }

    // MARK: The user takes over

    @Test func aQuickHandIsNoticedAtOnce() async {
        mouse.handMoves(from: .milliseconds(100), x: 0, y: 2)
        #expect(await draw() == .userMoved)
        #expect(mouse.isReleased)
        #expect(clock.elapsed <= .milliseconds(116))
        // The pointer stays with the user.
        #expect(mouse.events.last.map { if case .up = $0 { true } else { false } } == true)
    }

    /// Every event pulls the pointer back, so this hand never gets six points away.
    @Test(arguments: [(CGFloat(0), CGFloat(0.25)), (0.25, 0), (-0.2, -0.2), (0.1, 0.4)])
    func aSlowHandIsNoticedSoon(x: CGFloat, y: CGFloat) async {
        mouse.handMoves(from: .milliseconds(100), x: x, y: y)
        #expect(await draw() == .userMoved)
        #expect(mouse.isReleased && clock.elapsed <= .milliseconds(180))
    }

    @Test func aHandThatMovesBeforeThePressPreventsIt() async {
        mouse.handMoves(from: .zero, x: 3)
        #expect(await draw() == .userMoved)
        #expect(mouse.presses == 0)
    }

    @Test func aHeldButtonPreventsEverything() async {
        mouse.press()
        #expect(pointer.begin() == nil)
        #expect(mouse.events.isEmpty)
    }

    /// The place that is read is an earlier one, and the first move is a jump.
    @Test(arguments: [0, 5, 8, 20, 50, 100]) func aPointerThatLagsBehindIsNoHand(lag: Int) async {
        mouse.lags(.milliseconds(lag))
        #expect(await draw() == .finished)
        #expect(mouse.isReleased && mouse.events.last == .move(FakeMouse.start))
    }

    @Test(arguments: [0, 20, 50]) func aHandIsNoticedInSpiteOfTheLag(lag: Int) async {
        mouse.lags(.milliseconds(lag))
        mouse.handMoves(from: .milliseconds(200), x: 0, y: 2)
        #expect(await draw() == .userMoved)
        #expect(clock.elapsed <= .milliseconds(200 + lag + 40))
    }

    /// Closed shapes, and strokes that begin where another one ended or passed.
    @Test func placesThatComeAgainAreNoHand() async {
        mouse.lags(.milliseconds(20))
        let circle = ScreenGuidePointerPath.places(
            through: [CGPoint(x: 100, y: 100), CGPoint(x: 140, y: 140), CGPoint(x: 100, y: 180), CGPoint(x: 60, y: 140), CGPoint(x: 100, y: 100)],
            within: Self.bounds
        )
        let result = await run { pointer, hand, mayGoOn in
            for path in [circle, circle, Array(circle.dropFirst(10)), Array(circle.reversed())] {
                guard await pointer.reach(path[0], &hand, mayGoOn: mayGoOn) == .finished else { return .failed }
                let drawn = await pointer.draw(path, &hand, mayGoOn: mayGoOn)
                if drawn != .finished { return drawn }
            }
            return .finished
        }
        #expect(result == .finished && mouse.presses == 4 && mouse.isReleased)
    }

    @Test func nothingIsPressedWhereThePointerNeverArrives() async {
        mouse.stopWorking()
        #expect(await draw() == .failed)
        #expect(mouse.events == [.move(line[0])])
    }

    // MARK: The curve

    @Test func twoPointsAreAStraightLine() {
        #expect(line.first == CGPoint(x: 100, y: 100) && line.last == CGPoint(x: 300, y: 100) && line.count == 51)
        #expect(line.allSatisfy { $0.y == 100 })
    }

    @Test func aCurveGoesThroughItsPointsInSmallSteps() {
        let points = [CGPoint(x: 100, y: 300), CGPoint(x: 160, y: 200), CGPoint(x: 300, y: 260), CGPoint(x: 310, y: 400)]
        let places = ScreenGuidePointerPath.places(through: points, within: Self.bounds)
        #expect(points.allSatisfy(places.contains))
        #expect(zip(places, places.dropFirst()).allSatisfy { ScreenGuidePointerPath.distance($0, $1) <= 6 })
        // Rounder than straight lines from point to point.
        #expect(places.contains { $0.y < 200 })
    }

    @Test func aCurveStaysInTheWindow() {
        let small = CGRect(x: 100, y: 100, width: 100, height: 100)
        let points = [CGPoint(x: 100, y: 200), CGPoint(x: 120, y: 100), CGPoint(x: 180, y: 100), CGPoint(x: 200, y: 200), CGPoint(x: 900, y: 0)]
        let places = ScreenGuidePointerPath.places(through: points, within: small)
        #expect(places.allSatisfy { small.insetBy(dx: -0.01, dy: -0.01).contains($0) } && places.count > 20)
    }

    @Test func repeatedPointsDoNoHarm() {
        let point = CGPoint(x: 100, y: 100), other = CGPoint(x: 110, y: 100)
        #expect(ScreenGuidePointerPath.places(through: [point, point, point], within: Self.bounds) == [point])
        let places = ScreenGuidePointerPath.places(through: [point, point, other, other, point], within: Self.bounds)
        #expect(places.first == point && places.last == point && places.contains(other))
        #expect(places.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        #expect(ScreenGuidePointerPath.places(through: [], within: Self.bounds).isEmpty)
    }

    /// The largest drawing that is allowed must fit into two minutes.
    @Test func aHugeDrawingGetsWiderSteps() {
        let bounds = CGRect(x: 0, y: 0, width: 3000, height: 2000)
        let stroke = (0..<200).map { CGPoint(x: $0.isMultiple(of: 2) ? 0 : 3000, y: CGFloat($0) * 10) }
        let paths = ScreenGuidePointerPath.paths(Array(repeating: stroke, count: 15), within: bounds)
        #expect(paths.count == 15 && paths.reduce(0) { $0 + $1.count } <= ScreenGuidePointerPath.maximumPlaces + 3000)
        #expect(ScreenGuidePointerPath.paths([[CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100)]], within: bounds) == [line])
    }
}
