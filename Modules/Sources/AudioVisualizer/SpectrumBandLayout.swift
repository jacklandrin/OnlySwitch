import Foundation

/// Log-spaced FFT band layout with per-band A-weighting for one sample rate.
public struct SpectrumBandLayout: Sendable, Equatable {
    public static let defaultBandCount = 24
    public let sampleRate: Double
    public let fftSize: Int
    /// Half-open FFT bin ranges per band, each non-empty and strictly increasing.
    public let binRanges: [Range<Int>]
    /// A-weighting in dB at each band's geometric center frequency.
    public let weightsDB: [Float]
    public let centerFrequencies: [Float]

    public init(
        sampleRate: Double,
        fftSize: Int = 2048,
        bandCount: Int = defaultBandCount,
        lowerFrequency: Float = 40,
        upperFrequency: Float = 16_000
    ) {
        self.sampleRate = sampleRate
        self.fftSize = fftSize
        let count = max(bandCount, 1)
        let lower = Double(lowerFrequency)
        let upper = min(Double(upperFrequency), sampleRate / 2 * 0.95)
        let binHz = sampleRate / Double(fftSize)
        let edges = (0...count).map { lower * pow(upper / lower, Double($0) / Double(count)) }

        var lows = [Int](repeating: 0, count: count)
        var highs = [Int](repeating: 0, count: count)
        var previousUpper = 0
        for index in 0..<count {
            let low = max(Int((edges[index] / binHz).rounded(.down)), previousUpper)
            let high = max(Int((edges[index + 1] / binHz).rounded(.down)), low + 1)
            lows[index] = low
            highs[index] = high
            previousUpper = high
        }
        // Enforce the half-spectrum limit by shrinking the lowest bands towards one bin each.
        var limit = fftSize / 2
        for index in stride(from: count - 1, through: 0, by: -1) {
            highs[index] = min(highs[index], limit)
            lows[index] = max(0, min(lows[index], highs[index] - 1))
            limit = lows[index]
        }

        binRanges = zip(lows, highs).map { $0..<$1 }
        let centers = (0..<count).map { Float((edges[$0] * edges[$0 + 1]).squareRoot()) }
        centerFrequencies = centers
        weightsDB = centers.map { Self.aWeightingDB(frequency: $0) }
    }

    /// IEC 61672 A-weighting in dB, normalized to 0 dB at 1 kHz.
    public static func aWeightingDB(frequency: Float) -> Float {
        let f2 = Double(frequency) * Double(frequency)
        let numerator = 12_194.0 * 12_194.0 * f2 * f2
        let denominator = (f2 + 20.6 * 20.6)
            * ((f2 + 107.7 * 107.7) * (f2 + 737.9 * 737.9)).squareRoot()
            * (f2 + 12_194.0 * 12_194.0)
        guard denominator > 0, numerator > 0 else { return -120 }
        return Float(20 * log10(numerator / denominator) + 2.0)
    }
}
