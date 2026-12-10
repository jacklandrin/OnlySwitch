import Foundation
import Testing
@testable import AudioVisualizer

struct SpectrumBandLayoutTests {
    static let sampleRates: [Double] = [22_050, 44_100, 48_000, 96_000]

    @Test(arguments: sampleRates)
    func bandsAreNonEmptyIncreasingAndBelowNyquist(sampleRate: Double) {
        let layout = SpectrumBandLayout(sampleRate: sampleRate)
        #expect(layout.binRanges.count == SpectrumBandLayout.defaultBandCount)
        #expect(layout.binRanges.allSatisfy { $0.isEmpty == false && $0.lowerBound >= 0 && $0.upperBound <= 1024 })
        for (lower, upper) in zip(layout.binRanges, layout.binRanges.dropFirst()) {
            #expect(lower.upperBound <= upper.lowerBound, "bands overlap or go backwards: \(lower) then \(upper)")
        }
    }

    @Test(arguments: sampleRates)
    func perBandArraysMatchBandCount(sampleRate: Double) {
        let layout = SpectrumBandLayout(sampleRate: sampleRate)
        #expect(layout.weightsDB.count == layout.binRanges.count)
        #expect(layout.centerFrequencies.count == layout.binRanges.count)
        #expect(layout.sampleRate == sampleRate)
        #expect(layout.fftSize == 2048)
    }

    @Test func centersAreLogSpacedBetweenLimits() throws {
        let layout = SpectrumBandLayout(sampleRate: 44_100)
        let first = try #require(layout.centerFrequencies.first)
        let last = try #require(layout.centerFrequencies.last)
        #expect(first > 40 && first < 60)
        #expect(last < 16_000)
        let ratios = zip(layout.centerFrequencies, layout.centerFrequencies.dropFirst()).map { $1 / $0 }
        let firstRatio = try #require(ratios.first)
        #expect(firstRatio > 1)
        #expect(ratios.allSatisfy { abs($0 - firstRatio) < 0.01 }, "center ratios are not constant: \(ratios)")
    }

    @Test(arguments: sampleRates)
    func centersAreStrictlyIncreasingAndInsideAudibleRange(sampleRate: Double) throws {
        let layout = SpectrumBandLayout(sampleRate: sampleRate)
        try #require(layout.centerFrequencies.isEmpty == false)
        #expect(zip(layout.centerFrequencies, layout.centerFrequencies.dropFirst()).allSatisfy { $0 < $1 })
        #expect(layout.centerFrequencies.allSatisfy { $0 >= 40 && $0 <= 16_000 && Double($0) < sampleRate / 2 })
    }

    @Test(arguments: sampleRates)
    func highestBandReachesTowardTheUpperLimit(sampleRate: Double) throws {
        // The top band must cover high frequencies, not collapse near the bottom of the spectrum.
        let layout = SpectrumBandLayout(sampleRate: sampleRate)
        let top = try #require(layout.binRanges.last)
        let binHz = sampleRate / 2048
        let expectedUpper = min(16_000, sampleRate / 2 * 0.95)
        #expect(Double(top.upperBound) * binHz > expectedUpper * 0.8)
    }

    @Test func aWeightingMatchesReferencePoints() {
        // IEC 61672 reference values.
        #expect(abs(SpectrumBandLayout.aWeightingDB(frequency: 1_000)) < 0.1)
        #expect(abs(SpectrumBandLayout.aWeightingDB(frequency: 100) - (-19.1)) < 0.2)
        #expect(abs(SpectrumBandLayout.aWeightingDB(frequency: 50) - (-30.2)) < 0.2)
        #expect(abs(SpectrumBandLayout.aWeightingDB(frequency: 2_000) - 1.2) < 0.2)
        #expect(abs(SpectrumBandLayout.aWeightingDB(frequency: 10_000) - (-2.5)) < 0.2)
    }

    @Test(arguments: [44_100.0, 48_000.0, 96_000.0])
    func weightsAreAWeightingAtEachBandCenter(sampleRate: Double) throws {
        let layout = SpectrumBandLayout(sampleRate: sampleRate)
        try #require(layout.weightsDB.count == layout.centerFrequencies.count)
        try #require(layout.weightsDB.isEmpty == false)
        for (weight, center) in zip(layout.weightsDB, layout.centerFrequencies) {
            #expect(abs(weight - SpectrumBandLayout.aWeightingDB(frequency: center)) < 0.001)
        }
    }

    @Test func weightsAttenuateBassMoreThanMidrange() throws {
        let layout = SpectrumBandLayout(sampleRate: 48_000)
        let bass = try #require(layout.weightsDB.first)
        let mid = try #require(layout.weightsDB.dropFirst(layout.weightsDB.count / 2).first)
        #expect(bass < -20)
        #expect(mid > bass)
    }

    @Test func lowSampleRateClampsUpperBandToNyquist() throws {
        let layout = SpectrumBandLayout(sampleRate: 22_050)
        let last = try #require(layout.centerFrequencies.last)
        #expect(last <= 11_025)
    }

    @Test(arguments: [8, 16, 32])
    func honorsCustomBandCount(bandCount: Int) {
        let layout = SpectrumBandLayout(sampleRate: 48_000, bandCount: bandCount)
        #expect(layout.binRanges.count == bandCount)
        #expect(layout.weightsDB.count == bandCount)
        #expect(layout.centerFrequencies.count == bandCount)
    }

    @Test func largerFFTKeepsBinsWithinItsHalfSize() {
        let layout = SpectrumBandLayout(sampleRate: 48_000, fftSize: 4096)
        #expect(layout.binRanges.count == SpectrumBandLayout.defaultBandCount)
        #expect(layout.binRanges.allSatisfy { $0.isEmpty == false && $0.upperBound <= 2048 })
    }

    @Test func layoutsAreEqualOnlyForTheSameSampleRate() {
        #expect(SpectrumBandLayout(sampleRate: 44_100) == SpectrumBandLayout(sampleRate: 44_100))
        #expect(SpectrumBandLayout(sampleRate: 44_100) != SpectrumBandLayout(sampleRate: 48_000))
    }
}
