import Foundation
@testable import AudioVisualizer

/// Deterministic synthetic signals for analyzer and ring tests.
enum SignalFixtures {
    static func sine(_ hz: Double, rate: Double, n: Int, amp: Float = 0.5, phase: Double = 0) -> [Float] {
        (0..<n).map { amp * Float(sin(2 * Double.pi * hz * Double($0) / rate + phase)) }
    }

    /// Uniform noise in -amp...amp from a fixed-seed LCG, so every run sees identical samples.
    static func noise(n: Int, amp: Float = 1, seed: UInt64 = 0x5EED) -> [Float] {
        var state = seed
        return (0..<n).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let unit = Float(state >> 40) / Float(1 << 24)
            return amp * (unit * 2 - 1)
        }
    }

    /// Clipped square wave alternating +-1: the hardest full-scale input.
    static func clippedSquare(n: Int, period: Int = 16) -> [Float] {
        (0..<n).map { ($0 / (period / 2)).isMultiple(of: 2) ? 1 : -1 }
    }

    /// 0, 1, 2, ... as floats (exact below 2^24), for checking order through the ring.
    static func ramp(from start: Int = 0, count: Int) -> [Float] {
        (start..<(start + count)).map(Float.init)
    }
}

/// Runs one analysis with levels prefilled with NaN, so any level the analyzer never wrote is visible.
func analyzeOnce(
    _ analyzer: SpectrumAnalyzer,
    _ samples: [Float],
    bandCount: Int = SpectrumBandLayout.defaultBandCount
) -> (levels: [Float], rms: Float) {
    var levels = [Float](repeating: .nan, count: bandCount)
    let rms = samples.withUnsafeBufferPointer { window in
        levels.withUnsafeMutableBufferPointer { analyzer.analyze(window: window, into: $0) }
    }
    return (levels, rms)
}

/// Index of the loudest band; ties resolve to the lowest index.
func loudestBand(_ levels: [Float]) -> Int? {
    levels.indices.max { levels[$0] < levels[$1] || (levels[$0] == levels[$1] && $0 > $1) }
}
