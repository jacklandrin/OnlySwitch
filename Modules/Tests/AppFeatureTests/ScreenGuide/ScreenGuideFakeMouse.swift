import ComposableArchitecture
import CoreGraphics
import Foundation
@testable import AppFeature

/// A pointer that exists only here. Like the real one, it shows a posted event a little later, and a hand on the mouse
/// moves it on from wherever the last event put it.
final class FakeMouse: ScreenGuidePointing {
    private struct State {
        var events: [(event: ScreenGuidePointerEvent, at: Duration)] = []
        var start = CGPoint(x: 900, y: 700)
        var lag: Duration = .zero
        var hand: (from: Duration, speed: CGVector)?
        var isPressed = false
        var works = true
        var refuses: @Sendable (ScreenGuidePointerEvent) -> Bool = { _ in false }
        var onPost: @Sendable (ScreenGuidePointerEvent, Int) -> Void = { _, _ in }
    }

    static let start = CGPoint(x: 900, y: 700)
    let clock: JumpingClock
    private let state = LockIsolated(State())

    init(clock: JumpingClock) { self.clock = clock }

    var events: [ScreenGuidePointerEvent] { state.withValue { $0.events.map(\.event) } }
    var times: [Duration] { state.withValue { $0.events.map(\.at) } }
    /// The button is up again, and went down as often as it went up.
    var isReleased: Bool {
        var isDown = false
        for event in events {
            switch event {
            case .down: if isDown { return false } else { isDown = true }
            case .up: if isDown { isDown = false } else { return false }
            case .move: if isDown { return false }
            case .drag: if !isDown { return false }
            case .wheel: if isDown { return false }
            }
        }
        return !isDown
    }
    var presses: Int { events.count { if case .down = $0 { true } else { false } } }
    var drags: [CGPoint] { events.compactMap { if case let .drag(place) = $0 { place } else { nil } } }

    /// How far the wheel was turned in all.
    var turned: Int32 { events.reduce(0) { if case let .wheel(_, dy) = $1 { $0 + dy } else { $0 } } }

    func lags(_ lag: Duration) { state.withValue { $0.lag = lag } }
    /// From this moment on, in points per millisecond.
    func handMoves(from: Duration, x: CGFloat, y: CGFloat = 0) { state.withValue { $0.hand = (from, CGVector(dx: x, dy: y)) } }
    func press() { state.withValue { $0.isPressed = true } }
    /// Events are taken but the pointer stays where it is.
    func stopWorking() { state.withValue { $0.works = false } }
    func refuse(_ refuses: @escaping @Sendable (ScreenGuidePointerEvent) -> Bool) { state.withValue { $0.refuses = refuses } }
    /// Runs after each event, with the number of events so far.
    func onPost(_ onPost: @escaping @Sendable (ScreenGuidePointerEvent, Int) -> Void) { state.withValue { $0.onPost = onPost } }

    func isPressed() -> Bool { state.withValue { $0.isPressed } }

    func location() -> CGPoint {
        let now = clock.elapsed
        return state.withValue { state in
            let shown = state.works ? state.events.last { $0.at + state.lag <= now } : nil
            var place = shown?.event.place ?? state.start
            if let hand = state.hand, now > hand.from {
                let since = max(hand.from, shown.map { $0.at + state.lag } ?? .zero)
                let time = CGFloat((now - since) / .milliseconds(1))
                place.x += hand.speed.dx * time
                place.y += hand.speed.dy * time
            }
            return place
        }
    }

    func post(_ event: ScreenGuidePointerEvent) -> Bool {
        let now = clock.elapsed
        let (isPosted, onPost, count) = state.withValue { state in
            if state.refuses(event) { return (false, state.onPost, 0) }
            state.events.append((event, now))
            return (true, state.onPost, state.events.count)
        }
        if isPosted { onPost(event, count) }
        return isPosted
    }
}
