import Foundation

/// Pure decisions about when the visualizer runs and how often it redraws.
public enum VisualizerActivity {
    /// The visualizer subscribes to spectrum (the analysis demand) only while all three hold.
    public static func isActive(enabled: Bool, isPlaying: Bool, isHostVisible: Bool) -> Bool {
        enabled && isPlaying && isHostVisible
    }
}

public enum WaveformSchedule: Equatable, Sendable {
    /// Continuous flow at a capped frame rate.
    case animation(minimumInterval: Double)
    /// Slow redraws that only apply opacity changes (Reduce Motion).
    case periodic(interval: Double)
    /// No ticking.
    case paused

    public static let frameInterval = 1.0 / 30
    /// The Dock glow is on screen as long as music plays, so it draws less often to save CPU.
    public static let dockFrameInterval = 1.0 / 20
    public static let reducedMotionInterval = 0.5

    public static func choose(
        isAnimating: Bool,
        reduceMotion: Bool,
        frameInterval: Double = frameInterval
    ) -> WaveformSchedule {
        guard isAnimating else { return .paused }
        return reduceMotion ? .periodic(interval: reducedMotionInterval) : .animation(minimumInterval: frameInterval)
    }
}
