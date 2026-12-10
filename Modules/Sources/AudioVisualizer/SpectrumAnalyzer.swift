import Accelerate
import Foundation

/// Not thread-safe. Owned by one serial queue. Performs no heap allocation after init
/// (a sample-rate change rebuilds the band layout, which allocates its small arrays).
public final class SpectrumAnalyzer {
    /// Auto-gain: the ceiling never drops below this, so quiet streams still move but silence stays dark.
    private static let minimumCeilingDB: Float = -40
    private static let dynamicRangeDB: Float = 60
    /// 3 s at the 24 Hz analysis rate.
    private static let fallPerFrameDB: Float = 60 / 72
    private static let powerFloor: Float = 1e-12

    public let fftSize: Int
    public private(set) var layout: SpectrumBandLayout

    private let bandCount: Int
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup
    private let hann: UnsafeMutablePointer<Float>
    private let windowed: UnsafeMutablePointer<Float>
    private let real: UnsafeMutablePointer<Float>
    private let imag: UnsafeMutablePointer<Float>
    private let power: UnsafeMutablePointer<Float>
    private let bandDB: UnsafeMutablePointer<Float>
    private var ceilingDB = SpectrumAnalyzer.minimumCeilingDB

    public init(sampleRate: Double, fftSize: Int = 2048, bandCount: Int = SpectrumBandLayout.defaultBandCount) {
        precondition(fftSize >= 4 && fftSize & (fftSize - 1) == 0, "fftSize must be a power of two")
        self.fftSize = fftSize
        self.bandCount = max(bandCount, 1)
        layout = SpectrumBandLayout(sampleRate: sampleRate, fftSize: fftSize, bandCount: bandCount)
        log2n = vDSP_Length(fftSize.trailingZeroBitCount)
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            preconditionFailure("vDSP_create_fftsetup failed")
        }
        fftSetup = setup
        let half = fftSize / 2
        hann = .allocate(capacity: fftSize)
        windowed = .allocate(capacity: fftSize)
        real = .allocate(capacity: half)
        imag = .allocate(capacity: half)
        power = .allocate(capacity: half)
        bandDB = .allocate(capacity: self.bandCount)
        for index in 0..<fftSize {
            hann[index] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(index) / Double(fftSize)))
        }
        windowed.initialize(repeating: 0, count: fftSize)
        real.initialize(repeating: 0, count: half)
        imag.initialize(repeating: 0, count: half)
        power.initialize(repeating: 0, count: half)
        bandDB.initialize(repeating: 0, count: self.bandCount)
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
        hann.deallocate()
        windowed.deallocate()
        real.deallocate()
        imag.deallocate()
        power.deallocate()
        bandDB.deallocate()
    }

    /// Rebuilds the layout and weights only when the rate changes.
    public func updateSampleRate(_ sampleRate: Double) {
        guard sampleRate != layout.sampleRate else { return }
        layout = SpectrumBandLayout(sampleRate: sampleRate, fftSize: fftSize, bandCount: bandCount)
    }

    /// `window` must hold `fftSize` mono samples. It writes `bandCount` levels in 0...1 and returns RMS in 0...1.
    @discardableResult
    public func analyze(window: UnsafeBufferPointer<Float>, into levels: UnsafeMutableBufferPointer<Float>) -> Float {
        guard let input = window.baseAddress, window.count >= fftSize, levels.count >= bandCount else {
            for index in 0..<levels.count { levels[index] = 0 }
            return 0
        }
        let half = fftSize / 2
        let n = vDSP_Length(fftSize)

        var meanSquare: Float = 0
        vDSP_measqv(input, 1, &meanSquare, n)
        vDSP_vmul(input, 1, hann, 1, windowed, 1, n)
        var split = DSPSplitComplex(realp: real, imagp: imag)
        windowed.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
            vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
        }
        vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
        imag[0] = 0 // packed Nyquist; not part of the band range
        vDSP_zvmags(&split, 1, power, 1, vDSP_Length(half))
        // zrip scales by 2, so |X|^2 is 4x the true DFT power; normalize by (2 * fftSize)^2.
        var scale = 1 / (4 * Float(fftSize) * Float(fftSize))
        vDSP_vsmul(power, 1, &scale, power, 1, vDSP_Length(half))

        var maxDB = -Float.infinity
        for (band, range) in layout.binRanges.enumerated() where band < bandCount {
            var mean: Float = 0
            let upper = min(range.upperBound, half)
            let lower = min(range.lowerBound, upper)
            if upper > lower {
                vDSP_meanv(power + lower, 1, &mean, vDSP_Length(upper - lower))
            }
            if !(mean > Self.powerFloor) { mean = Self.powerFloor }
            let db = 10 * log10f(mean) + layout.weightsDB[band]
            bandDB[band] = db
            maxDB = max(maxDB, db)
        }

        ceilingDB = max(Self.minimumCeilingDB, max(maxDB, ceilingDB - Self.fallPerFrameDB))
        let floorDB = ceilingDB - Self.dynamicRangeDB
        for band in 0..<bandCount {
            let level = (bandDB[band] - floorDB) / Self.dynamicRangeDB
            levels[band] = level > 0 ? min(level, 1) : 0 // NaN also maps to 0
        }

        let rms = meanSquare.squareRoot()
        return rms.isFinite ? min(rms, 1) : 0
    }

    /// Clears auto-gain.
    public func reset() {
        ceilingDB = Self.minimumCeilingDB
    }
}
