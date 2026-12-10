import Foundation
import Observation

/// Main-actor holder of the `SpectrumInterpolator`, fed by the spectrum stream.
/// The interpolator is display state mutated while drawing, so it is excluded from observation.
@MainActor @Observable
public final class WaveformRenderModel {
    @ObservationIgnored private var interpolator = SpectrumInterpolator()
    @ObservationIgnored private var glowResponse = AmbientGlowResponse()

    public init() {}

    /// A new playback subscription starts its sequence at zero; never compare it with an old station.
    public func reset() {
        interpolator = SpectrumInterpolator()
        glowResponse.reset()
    }

    /// Stamps the frame with a monotonic time.
    public func receive(_ frame: SpectrumFrame) {
        receive(frame, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Explicit-time entry point (tests and previews).
    public func receive(_ frame: SpectrumFrame, at time: Double) {
        if interpolator.receive(frame, at: time) {
            glowResponse.receive(levels: frame.unitLevels, energy: frame.unitRMS, at: time)
        }
    }

    public func output(at time: Double, forceIdle: Bool) -> SpectrumInterpolator.Output {
        interpolator.step(to: time, forceIdle: forceIdle)
    }
    public func glowOutput(at time: Double, forceIdle: Bool) -> AmbientGlowFrame {
        let spectrum = output(at: time, forceIdle: forceIdle)
        return AmbientGlowFrame(spectrum: spectrum, responseLevels: glowResponse.output(at: time, isIdle: spectrum.isIdle))
    }

}
