import CoreGraphics

enum ScreenGuidePointerResult: Equatable, Sendable {
    case finished, userMoved, stopped, failed
}

/// Where the pointer may be if only this app moved it.
struct ScreenGuidePointerTrail: Equatable, Sendable {
    /// Posted places are half points, so a difference below this is rounding.
    static let rounding: CGFloat = 0.75
    static let limit: CGFloat = 6
    /// Half a second of events, far more than the reported place can lag behind.
    static let maximumPlaces = 64

    /// Oldest first. The reported place is one of these, and it never goes back to an earlier one.
    private(set) var places: [CGPoint]
    private var drift: CGFloat = 0

    init(_ place: CGPoint) { places = [place] }

    var last: CGPoint { places[places.count - 1] }

    mutating func add(_ place: CGPoint) {
        places.append(place)
        if places.count > Self.maximumPlaces { places.removeFirst() }
    }

    /// Whether someone else moved the pointer to this reported place. Every posted event pulls the pointer back, so a slow
    /// hand never gets far from the trail; small differences in a row therefore add up.
    mutating func isLeft(by real: CGPoint) -> Bool {
        if let index = places.firstIndex(where: { ScreenGuidePointerPath.distance($0, real) <= Self.rounding }) {
            places.removeFirst(index)
            drift /= 2
            return false
        }
        let nearest = places.map { ScreenGuidePointerPath.distance($0, real) }.min() ?? .infinity
        drift += nearest
        // Written so that a place that is not a number counts as left.
        return !(drift <= Self.limit)
    }
}

/// Moves, presses and releases the pointer, one event at a time. Knows nothing about apps: whoever uses it checks what is
/// under a place, between `reach` and pressing. Points are global top-left coordinates.
struct ScreenGuidePointer: Sendable {
    /// One gesture, from taking the pointer to giving it back.
    struct Hand: Equatable, Sendable {
        /// Where the user left the pointer.
        let origin: CGPoint
        fileprivate(set) var trail: ScreenGuidePointerTrail
        /// The button went down or the wheel was turned at least once, so something may have happened.
        fileprivate(set) var hasPressed = false
    }

    static let interval: Duration = .milliseconds(8)
    /// Between strokes, and how long a click is held.
    static let pause: Duration = .milliseconds(30)
    /// Points.
    static let wheelStep: Int32 = 40
    /// How often the place is read until the pointer has arrived, about a quarter of a second.
    private static let arrivalChecks = 32

    /// Six quiet readings, within five seconds.
    private static let restNeeded = 6
    private static let restChecks = 100
    private static let restInterval: Duration = .milliseconds(50)

    let pointing: any ScreenGuidePointing
    let clock: any Clock<Duration>

    /// Waits until the pointer has rested for a moment. The user has often just clicked Confirm, and that movement does not
    /// mean anything yet. False when it never rests.
    func rests(mayGoOn: @Sendable () -> Bool) async -> Bool {
        var place = pointing.location()
        var quiet = 0
        for _ in 0..<Self.restChecks {
            guard mayGoOn(), await sleep(Self.restInterval) else { return false }
            let now = pointing.location()
            let isQuiet = !pointing.isPressed() && ScreenGuidePointerPath.distance(now, place) <= ScreenGuidePointerTrail.rounding
            quiet = isQuiet ? quiet + 1 : 0
            place = now
            if quiet == Self.restNeeded { return true }
        }
        return false
    }

    /// Nil while the user holds a mouse button.
    func begin() -> Hand? {
        guard !pointing.isPressed() else { return nil }
        let origin = pointing.location()
        return Hand(origin: origin, trail: ScreenGuidePointerTrail(origin))
    }

    /// Moves without pressing and waits until the pointer is really there. This is a jump, and the reported place follows
    /// late; pressing earlier could press somewhere else.
    func reach(_ place: CGPoint, _ hand: inout Hand, mayGoOn: @Sendable () -> Bool) async -> ScreenGuidePointerResult {
        if let end = end(&hand, mayGoOn) { return end }
        guard post(.move(place), &hand) else { return .failed }
        var wasThere = false
        for _ in 0..<Self.arrivalChecks {
            guard await sleep(Self.interval) else { return .stopped }
            if let end = end(&hand, mayGoOn) { return end }
            let isThere = ScreenGuidePointerPath.distance(pointing.location(), place) <= ScreenGuidePointerTrail.rounding
            // The stroke before may lead through the same place. Then once could still be on the way there.
            if isThere, wasThere || hand.trail.places.count == 1 {
                hand.trail = ScreenGuidePointerTrail(place)
                return .finished
            }
            wasThere = isThere
        }
        return .failed
    }

    /// The pointer must have reached the first place.
    func draw(_ path: [CGPoint], _ hand: inout Hand, mayGoOn: @Sendable () -> Bool) async -> ScreenGuidePointerResult {
        guard let first = path.first else { return .failed }
        if let end = end(&hand, mayGoOn) { return end }
        guard post(.down(first, count: 1), &hand) else { return .failed }
        hand.hasPressed = true
        // Nothing below throws or returns before the button is up again.
        let result = await drag(path.dropFirst(), &hand, mayGoOn)
        release(&hand, count: 1)
        return result
    }

    private func drag(_ path: ArraySlice<CGPoint>, _ hand: inout Hand, _ mayGoOn: @Sendable () -> Bool) async -> ScreenGuidePointerResult {
        for place in path {
            guard await sleep(Self.interval) else { return .stopped }
            if let end = end(&hand, mayGoOn) { return end }
            guard post(.drag(place), &hand) else { return .failed }
        }
        guard await sleep(Self.interval) else { return .stopped }
        return end(&hand, mayGoOn) ?? .finished
    }

    /// The pointer must have reached the place.
    func click(_ place: CGPoint, count: Int, _ hand: inout Hand, mayGoOn: @Sendable () -> Bool) async -> ScreenGuidePointerResult {
        for number in 1...max(1, count) {
            if number > 1 { guard await sleep(Self.pause) else { return .stopped } }
            if let end = end(&hand, mayGoOn) { return end }
            guard post(.down(place, count: number), &hand) else { return .failed }
            hand.hasPressed = true
            let slept = await sleep(Self.pause)
            let end = slept ? end(&hand, mayGoOn) : .stopped
            release(&hand, count: number)
            if let end { return end }
        }
        return .finished
    }

    /// Turns the wheel once, by at most `wheelStep`. The pointer must have reached the place.
    func turn(_ place: CGPoint, by distance: Int32, _ hand: inout Hand, mayGoOn: @Sendable () -> Bool) async -> ScreenGuidePointerResult {
        if let end = end(&hand, mayGoOn) { return end }
        guard post(.wheel(place, dy: max(-Self.wheelStep, min(Self.wheelStep, distance))), &hand) else { return .failed }
        hand.hasPressed = true
        guard await sleep(Self.interval) else { return .stopped }
        return end(&hand, mayGoOn) ?? .finished
    }

    /// Puts the pointer back, unless the run was stopped or the user has it.
    func finish(_ hand: inout Hand, mayGoOn: @Sendable () -> Bool) async -> ScreenGuidePointerResult {
        guard await sleep(Self.pause) else { return .stopped }
        return await reach(hand.origin, &hand, mayGoOn: mayGoOn)
    }

    /// Asked before every event.
    private func end(_ hand: inout Hand, _ mayGoOn: () -> Bool) -> ScreenGuidePointerResult? {
        if !mayGoOn() { return .stopped }
        return hand.trail.isLeft(by: pointing.location()) ? .userMoved : nil
    }

    private func post(_ event: ScreenGuidePointerEvent, _ hand: inout Hand) -> Bool {
        guard pointing.post(event) else { return false }
        if event.place != hand.trail.last { hand.trail.add(event.place) }
        return true
    }

    /// At the last place, so that the drawing gets no stray line to where the user moved the pointer.
    private func release(_ hand: inout Hand, count: Int) {
        for _ in 0..<3 where post(.up(hand.trail.last, count: count), &hand) { return }
    }

    /// False when cancelled.
    private func sleep(_ duration: Duration) async -> Bool {
        (try? await clock.sleep(for: duration, tolerance: .zero)) != nil && !Task.isCancelled
    }
}
