import Foundation

/// Audio-relative light response, independent of geometry and player volume baseline.
public struct AmbientGlowResponse: Sendable {
    private static let nominal = 0.2
    private static let baselineTime = 1.8
    private var baseline: [Double]?
    private var target = [Double](repeating: 0, count: 3)
    private var current = [Double](repeating: 0, count: 3)
    private var lastSampleTime: Double?
    private var lastOutputTime: Double?

    public init() {}

    /// Regional contrast and global RMS departures are measured relative to their own slow baselines.
    public mutating func receive(levels: [Float], energy: Float, at time: Double) {
        guard time.isFinite, lastSampleTime.map({ time >= $0 }) ?? true else { return }
        let regions = AmbientGlowBands.means(levels)
        let rms = AmbientGlowBands.unit(Double(energy)).squareRoot()
        let values = regions + [rms]
        // Silence carries no amplitude reference; the first music sample establishes its own baseline.
        if values.allSatisfy({ $0 == 0 }) {
            baseline = nil
            target = [0, 0, 0]
            lastSampleTime = time
            return
        }
        if baseline == nil || lastSampleTime.map({ time - $0 > SpectrumInterpolator.staleAfter }) == true {
            baseline = values
            target = regions.map { $0 > 0 || rms > 0 ? Self.nominal : 0 }
            current = target
            lastOutputTime = time
        } else if var baseline {
            let dt = max(0, time - (lastSampleTime ?? time))
            let alpha = 1 - exp(-dt / Self.baselineTime)
            for index in values.indices { baseline[index] += (values[index] - baseline[index]) * alpha }
            for index in regions.indices {
                let nominal = regions[index] > 0 || rms > 0 ? Self.nominal : 0
                target[index] = AmbientGlowBands.unit(nominal + 5.5 * (regions[index] - baseline[index])
                    + 1.8 * (rms - baseline[3]))
            }
            self.baseline = baseline
        }
        lastSampleTime = time
    }

    /// Display smoothing does not generate motion: unchanging samples give unchanging intensity.
    public mutating func output(at time: Double, isIdle: Bool) -> [Float] {
        if isIdle { reset(); return [0, 0, 0] }
        guard time.isFinite else { return current.map(Float.init) }
        guard let lastSampleTime, time - lastSampleTime <= SpectrumInterpolator.staleAfter else {
            reset()
            return [0, 0, 0]
        }
        let dt = max(0, time - (lastOutputTime ?? time))
        lastOutputTime = max(lastOutputTime ?? time, time)
        for index in current.indices {
            let tau = target[index] > current[index] ? 0.055 : 0.12
            current[index] += (target[index] - current[index]) * (1 - exp(-dt / tau))
        }
        return current.map(Float.init)
    }

    public mutating func reset() { self = Self() }
}
