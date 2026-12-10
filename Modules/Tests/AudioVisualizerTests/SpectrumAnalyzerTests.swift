import Foundation
import Testing
@testable import AudioVisualizer

struct SpectrumAnalyzerTests {
    /// 3 s of analysis frames at the 24 Hz frame rate.
    static let threeSecondsOfFrames = 72

    @Test(arguments: [44_100.0, 48_000.0])
    func sinePeaksInMatchingBand(sampleRate: Double) throws {
        let analyzer = SpectrumAnalyzer(sampleRate: sampleRate)
        let (levels, _) = analyzeOnce(analyzer, SignalFixtures.sine(1_000, rate: sampleRate, n: 2048))
        // Nearest bin: at 48 kHz 1 kHz sits at bin 42.67, so truncating would pick the weaker neighbor.
        let bin = Int((1_000 / (sampleRate / 2048)).rounded())
        let expected = try #require(analyzer.layout.binRanges.firstIndex { $0.contains(bin) })
        #expect(loudestBand(levels) == expected)
    }

    @Test(arguments: [44_100.0, 48_000.0, 96_000.0], [4, 12, 20])
    func binCenteredSinePeaksInItsOwnBand(sampleRate: Double, band: Int) throws {
        let analyzer = SpectrumAnalyzer(sampleRate: sampleRate)
        try #require(analyzer.layout.binRanges.count == SpectrumBandLayout.defaultBandCount)
        let range = analyzer.layout.binRanges[band]
        let bin = (range.lowerBound + range.upperBound - 1) / 2
        let hz = Double(bin) * sampleRate / 2048
        let (levels, _) = analyzeOnce(analyzer, SignalFixtures.sine(hz, rate: sampleRate, n: 2048))
        #expect(loudestBand(levels) == band, "\(hz) Hz at \(sampleRate) Hz landed in the wrong band: \(levels)")
    }

    @Test func higherFrequencyPeaksInHigherBand() throws {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let peaks = try [150.0, 1_000.0, 6_000.0].map { hz in
            analyzer.reset()
            return try #require(loudestBand(analyzeOnce(analyzer, SignalFixtures.sine(hz, rate: 48_000, n: 2048)).levels))
        }
        #expect(peaks[0] < peaks[1])
        #expect(peaks[1] < peaks[2])
    }

    @Test func silenceIsZeroAndFinite() {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let (levels, rms) = analyzeOnce(analyzer, [Float](repeating: 0, count: 2048))
        #expect(levels.allSatisfy { $0 == 0 }, "silence produced \(levels)")
        #expect(rms == 0)
    }

    @Test func outputStaysInUnitRangeForClippedNoise() {
        let analyzer = SpectrumAnalyzer(sampleRate: 44_100)
        for seed in UInt64(1)...8 {
            let (levels, rms) = analyzeOnce(analyzer, SignalFixtures.noise(n: 2048, amp: 1, seed: seed))
            #expect(levels.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 }, "seed \(seed): \(levels)")
            #expect(rms.isFinite && rms >= 0 && rms <= 1)
        }
    }

    @Test(arguments: [Float(1), 100, 1e6])
    func extremeAmplitudesStayFiniteAndBounded(amplitude: Float) {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let square = SignalFixtures.clippedSquare(n: 2048).map { $0 * amplitude }
        let (levels, rms) = analyzeOnce(analyzer, square)
        #expect(levels.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 }, "amplitude \(amplitude): \(levels)")
        #expect(rms.isFinite && rms >= 0 && rms <= 1)
    }

    @Test func subnormalInputStaysFiniteAndSilent() {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let tiny = SignalFixtures.sine(1_000, rate: 48_000, n: 2048, amp: Float.leastNonzeroMagnitude * 4)
        let (levels, rms) = analyzeOnce(analyzer, tiny)
        #expect(levels.allSatisfy { $0.isFinite && $0 >= 0 && $0 < 0.1 }, "\(levels)")
        #expect(rms.isFinite && rms >= 0)
    }

    @Test func rmsGrowsWithAmplitude() {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let quiet = analyzeOnce(analyzer, SignalFixtures.sine(440, rate: 48_000, n: 2048, amp: 0.05)).rms
        let loud = analyzeOnce(analyzer, SignalFixtures.sine(440, rate: 48_000, n: 2048, amp: 0.8)).rms
        #expect(quiet > 0)
        #expect(loud > quiet)
        #expect(loud <= 1)
    }

    @Test func autoGainLiftsQuietSignalWithinThreeSeconds() throws {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let quiet = SignalFixtures.sine(1_000, rate: 48_000, n: 2048, amp: 0.01)
        var levels: [Float] = []
        for _ in 0..<Self.threeSecondsOfFrames { levels = analyzeOnce(analyzer, quiet).levels }
        let peak = try #require(levels.max())
        #expect(peak > 0.6, "quiet sine peak after 3 s: \(peak)")
    }

    @Test func loudTransientHoldsCeilingInsteadOfDroppingInstantly() throws {
        // Instant rise, ~3 s fall: right after a loud frame a quiet signal reads lower than once the ceiling has decayed.
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let loud = SignalFixtures.sine(1_000, rate: 48_000, n: 2048, amp: 0.9)
        let quiet = SignalFixtures.sine(1_000, rate: 48_000, n: 2048, amp: 0.01)
        _ = analyzeOnce(analyzer, loud)
        let justAfter = try #require(analyzeOnce(analyzer, quiet).levels.max())
        var settled: Float = 0
        for _ in 0..<Self.threeSecondsOfFrames { settled = analyzeOnce(analyzer, quiet).levels.max() ?? 0 }
        #expect(justAfter < settled, "just after transient \(justAfter), after 3 s \(settled)")
    }

    @Test func loudOnsetReachesFullScaleImmediately() throws {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let quiet = SignalFixtures.sine(1_000, rate: 48_000, n: 2048, amp: 0.001)
        for _ in 0..<Self.threeSecondsOfFrames { _ = analyzeOnce(analyzer, quiet) }
        let onset = analyzeOnce(analyzer, SignalFixtures.sine(1_000, rate: 48_000, n: 2048, amp: 0.9)).levels
        let peak = try #require(onset.max())
        #expect(peak > 0.99, "loud onset peak: \(peak)")
        #expect(peak <= 1)
    }

    @Test func autoGainNeverAmplifiesBelowFloor() {
        // The ceiling never drops under -40 dBFS, so a -120 dBFS sine stays near zero however long it plays.
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let faint = SignalFixtures.sine(1_000, rate: 48_000, n: 2048, amp: 1e-6)
        let offending = (0..<(Self.threeSecondsOfFrames * 2)).first { _ in
            analyzeOnce(analyzer, faint).levels.contains { ($0 >= 0 && $0 < 0.1) == false }
        }
        #expect(offending == nil, "faint sine was amplified at frame \(offending ?? -1)")
    }

    @Test func sampleRateChangeRebuildsLayout() {
        let analyzer = SpectrumAnalyzer(sampleRate: 44_100)
        analyzer.updateSampleRate(48_000)
        #expect(analyzer.layout.sampleRate == 48_000)
        #expect(analyzer.layout == SpectrumBandLayout(sampleRate: 48_000))
    }

    @Test func sampleRateChangeKeepsSinePeakInMatchingBand() throws {
        let analyzer = SpectrumAnalyzer(sampleRate: 44_100)
        analyzer.updateSampleRate(96_000)
        let (levels, _) = analyzeOnce(analyzer, SignalFixtures.sine(3_000, rate: 96_000, n: 2048))
        let bin = Int((3_000 / (96_000.0 / 2048)).rounded())
        let expected = try #require(analyzer.layout.binRanges.firstIndex { $0.contains(bin) })
        #expect(loudestBand(levels) == expected)
    }

    @Test func repeatedAnalysisIsDeterministicAfterReset() {
        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        let window = SignalFixtures.noise(n: 2048, amp: 0.3)
        let first = analyzeOnce(analyzer, window)
        analyzer.reset()
        let second = analyzeOnce(analyzer, window)
        #expect(first.levels.allSatisfy { $0.isFinite })
        #expect(first.levels == second.levels)
        #expect(first.rms == second.rms)
    }

    @Test func resetForgetsPreviousLoudness() {
        let window = SignalFixtures.sine(1_000, rate: 48_000, n: 2048, amp: 0.02)
        let fresh = analyzeOnce(SpectrumAnalyzer(sampleRate: 48_000), window).levels

        let analyzer = SpectrumAnalyzer(sampleRate: 48_000)
        _ = analyzeOnce(analyzer, SignalFixtures.clippedSquare(n: 2048))
        analyzer.reset()
        let afterReset = analyzeOnce(analyzer, window).levels

        #expect(fresh.allSatisfy { $0.isFinite })
        #expect(afterReset == fresh)
    }
}
