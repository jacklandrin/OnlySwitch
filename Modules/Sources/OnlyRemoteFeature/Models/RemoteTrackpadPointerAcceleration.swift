import Foundation

enum RemoteTrackpadPointerAcceleration {
    /// gain = 1 + 1.5 * clamp((speed - 100) / 900, 0, 1), with speed in points per second.
    static func accelerated(dx: Double, dy: Double, elapsed: Duration) -> (dx: Double, dy: Double) {
        let seconds = max(0.001, Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
        let speed = (dx * dx + dy * dy).squareRoot() / seconds
        let gain = 1 + 1.5 * min(1, max(0, (speed - 100) / 900))
        return (dx * gain, dy * gain)
    }
}
