/// Which optional trackpad gestures are on. One-finger pointing, clicks, drag and two-finger
/// scroll/right-click are always available; these extras require OnlyRemote Plus.
struct RemoteTrackpadGestureOptions: Equatable, Sendable {
    var pinchToZoom = true
    var threeFingerDrag = true
    var fourFingerGestures = true

    static let disabled = Self(pinchToZoom: false, threeFingerDrag: false, fourFingerGestures: false)
}
