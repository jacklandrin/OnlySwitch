import Foundation

/// Display-rate attack/release smoothing of `SpectrumFrame`s, with staleness detection and a decay to silence.
public struct SpectrumInterpolator: Sendable {
    public struct Output: Equatable, Sendable {
        public var levels: [Float]
        public var energy: Float
        public var isIdle: Bool

        public init(levels: [Float], energy: Float, isIdle: Bool) {
            self.levels = levels
            self.energy = energy
            self.isIdle = isIdle
        }
    }

    /// Seconds without frames before the output turns idle.
    public static let staleAfter: Double = 0.5
    /// Attack time constant (s). Reaches 90% in about 80 ms, i.e. within two spectrum frames.
    public var attack: Double = 0.035
    /// Release time constant (s).
    public var release: Double = 0.35

    /// Seconds for the live to idle crossfade (and back).
    private static let crossfade: Double = 0.4

    private var live: [Float]
    private var target: [Float]
    private var liveEnergy: Float = 0
    private var targetEnergy: Float = 0
    /// 0 = live spectrum, 1 = silence. Starts idle: nothing has arrived yet.
    private var idleBlend: Double = 1
    private var lastFrameTime: Double?
    private var lastSequence: UInt32?
    private var lastStepTime: Double?

    public init(bandCount: Int = SpectrumBandLayout.defaultBandCount) {
        let count = max(bandCount, 1)
        live = [Float](repeating: 0, count: count)
        target = live
    }

    /// Ignores invalid or out-of-order frames. A lower sequence is accepted once the stream is stale
    /// (the helper restarted and its counter began again).
    @discardableResult
    public mutating func receive(_ frame: SpectrumFrame, at time: Double) -> Bool {
        guard frame.isValid, time.isFinite else { return false }
        let stale = lastFrameTime.map { time - $0 > Self.staleAfter } ?? true
        if let lastSequence, !stale, frame.seq <= lastSequence { return false }
        let levels = frame.unitLevels
        if levels.count != live.count {
            live = [Float](repeating: 0, count: levels.count)
        }
        target = levels
        targetEnergy = frame.unitRMS
        lastSequence = frame.seq
        lastFrameTime = time
        return true
    }

    /// Exponential approach toward the target at display rate (frame-rate independent).
    /// Blends to zero when stale or `forceIdle`; never fabricates a musical pattern.
    public mutating func step(to time: Double, forceIdle: Bool) -> Output {
        let time = time.isFinite ? time : (lastStepTime ?? 0)
        let dt = max(0, time - (lastStepTime ?? time))
        lastStepTime = time

        let stale = lastFrameTime.map { time - $0 > Self.staleAfter } ?? true
        let idle = forceIdle || stale

        let attackAlpha = Float(1 - exp(-dt / max(attack, 1e-6)))
        let releaseAlpha = Float(1 - exp(-dt / max(release, 1e-6)))
        for index in live.indices {
            let alpha = target[index] > live[index] ? attackAlpha : releaseAlpha
            live[index] += (target[index] - live[index]) * alpha
        }
        liveEnergy += (targetEnergy - liveEnergy) * (targetEnergy > liveEnergy ? attackAlpha : releaseAlpha)

        let blendStep = dt / Self.crossfade
        idleBlend = min(1, max(0, idleBlend + (idle ? blendStep : -blendStep)))

        let blend = Float(idleBlend)
        let levels = live.map { min(max($0 * (1 - blend), 0), 1) }
        let energy = liveEnergy * (1 - blend)
        return Output(levels: levels, energy: min(max(energy, 0), 1), isIdle: idle)
    }
}
