import Foundation
import Testing
@testable import AudioVisualizer

struct SpectrumInterpolatorTests {
    static let bands = SpectrumBandLayout.defaultBandCount
    static let displayStep = 1.0 / 60
    static let frameInterval = 1.0 / 24

    static func frame(_ seq: UInt32, level: Float, rms: Float? = nil, bands: Int = bands) -> SpectrumFrame {
        SpectrumFrame(sequence: seq, levels: [Float](repeating: level, count: bands), rms: rms ?? level)
    }

    /// Feeds constant-level frames at 24 Hz while stepping at 60 Hz from `start` to `end`.
    /// Returns the next unused sequence number and the last output.
    @discardableResult
    static func feed(
        _ interpolator: inout SpectrumInterpolator, level: Float, from start: Double, to end: Double,
        seq: inout UInt32, forceIdle: Bool = false
    ) -> SpectrumInterpolator.Output {
        var nextFrame = start
        var time = start
        var output = interpolator.step(to: start, forceIdle: forceIdle)
        while time < end - 1e-9 {
            while nextFrame <= time + 1e-9 {
                interpolator.receive(frame(seq, level: level), at: nextFrame)
                seq += 1
                nextFrame += frameInterval
            }
            time = min(time + displayStep, end)
            output = interpolator.step(to: time, forceIdle: forceIdle)
        }
        return output
    }

    static func assertSane(_ output: SpectrumInterpolator.Output, sourceLocation: SourceLocation = #_sourceLocation) {
        for level in output.levels {
            #expect(level.isFinite, sourceLocation: sourceLocation)
            #expect((0...1).contains(level), "level \(level) out of range", sourceLocation: sourceLocation)
        }
        #expect(output.energy.isFinite, sourceLocation: sourceLocation)
        #expect((0...1).contains(output.energy), "energy \(output.energy) out of range", sourceLocation: sourceLocation)
    }

    static func mean(_ values: [Float]) -> Float {
        values.isEmpty ? 0 : values.reduce(0, +) / Float(values.count)
    }

    // MARK: - Attack / release

    @Test func attackReachesNinetyPercentWithinTwoSpectrumFrames() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 0
        // Warm up on silence so the idle crossfade has finished before the attack starts.
        Self.feed(&interpolator, level: 0, from: 0, to: 1, seq: &seq)
        let output = Self.feed(&interpolator, level: 1, from: 1, to: 1 + 1.0 / 12, seq: &seq)
        #expect(output.isIdle == false)
        try #require(output.levels.count == Self.bands)
        #expect(output.levels.allSatisfy { $0 >= 0.9 }, "attack too slow: \(output.levels)")
    }

    @Test func releaseIsSlowerThanAttack() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 0
        Self.feed(&interpolator, level: 1, from: 0, to: 1, seq: &seq)
        let output = Self.feed(&interpolator, level: 0, from: 1, to: 1 + 1.0 / 12, seq: &seq)
        try #require(output.levels.count == Self.bands)
        #expect(output.levels.allSatisfy { $0 > 0.5 }, "release too fast: \(output.levels)")
        #expect(output.levels.allSatisfy { $0 < 1 }, "release did not start: \(output.levels)")
    }

    @Test func convergesToSteadyTarget() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 0
        let output = Self.feed(&interpolator, level: 0.6, from: 0, to: 3, seq: &seq)
        #expect(output.isIdle == false)
        try #require(output.levels.count == Self.bands)
        for level in output.levels {
            #expect(abs(level - 0.6) <= 1.0 / 255 + 0.005, "did not converge: \(level)")
        }
    }

    @Test(arguments: [30.0, 120.0])
    func frameRateIndependent(displayRate: Double) throws {
        func run(rate: Double) -> [Float] {
            var interpolator = SpectrumInterpolator()
            var output = interpolator.step(to: 0, forceIdle: false)
            interpolator.receive(Self.frame(1, level: 0.8), at: 0)
            // 0.2 s lies on both the 30 Hz and the 120 Hz grid, so both runs see the change at the same step.
            let steps = Int((0.5 * rate).rounded())
            let changeStep = Int((0.2 * rate).rounded())
            for index in 1...steps {
                if index == changeStep + 1 { interpolator.receive(Self.frame(2, level: 0.1), at: 0.2) }
                output = interpolator.step(to: Double(index) / rate, forceIdle: false)
            }
            return output.levels
        }
        let reference = run(rate: 60)
        let other = run(rate: displayRate)
        try #require(reference.count == Self.bands)
        try #require(other.count == Self.bands)
        // A non-trivial value: both attack and release ran.
        #expect(reference.allSatisfy { $0 > 0.1 && $0 < 0.8 }, "unexpected reference: \(reference)")
        for (a, b) in zip(reference, other) {
            #expect(abs(a - b) <= 0.02, "60 Hz \(a) vs \(displayRate) Hz \(b)")
        }
    }

    @Test func oneLongStepMatchesTwoShortSteps() throws {
        var coarse = SpectrumInterpolator()
        var fine = SpectrumInterpolator()
        _ = coarse.step(to: 0, forceIdle: false)
        _ = fine.step(to: 0, forceIdle: false)
        coarse.receive(Self.frame(1, level: 1), at: 0)
        fine.receive(Self.frame(1, level: 1), at: 0)
        let one = coarse.step(to: 1.0 / 30, forceIdle: false)
        _ = fine.step(to: 1.0 / 60, forceIdle: false)
        let two = fine.step(to: 1.0 / 30, forceIdle: false)
        try #require(one.levels.count == Self.bands)
        try #require(two.levels.count == Self.bands)
        #expect(one.levels.allSatisfy { $0 > 0 }, "no movement after one step: \(one.levels)")
        for (a, b) in zip(one.levels, two.levels) {
            #expect(abs(a - b) <= 0.01)
        }
    }

    // MARK: - Energy

    @Test func energyFollowsLoudnessInUnitRange() {
        var loud = SpectrumInterpolator()
        var quiet = SpectrumInterpolator()
        var seqA: UInt32 = 0
        var seqB: UInt32 = 0
        let loudOutput = Self.feed(&loud, level: 1, from: 0, to: 1, seq: &seqA)
        let quietOutput = Self.feed(&quiet, level: 0, from: 0, to: 1, seq: &seqB)
        Self.assertSane(loudOutput)
        Self.assertSane(quietOutput)
        #expect(loudOutput.energy > 0.5)
        #expect(quietOutput.energy < 0.1)
    }

    // MARK: - Staleness and idle

    @Test func startsIdleBeforeAnyFrame() {
        var interpolator = SpectrumInterpolator()
        let output = interpolator.step(to: 0, forceIdle: false)
        #expect(output.isIdle)
        #expect(output.levels.count == Self.bands)
        Self.assertSane(output)
    }

    @Test func staleInputBecomesIdleAndBlendsSmoothly() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 0
        var previous = Self.feed(&interpolator, level: 1, from: 0, to: 1, seq: &seq)
        #expect(previous.isIdle == false)
        // The last frame arrived at or before t = 1; stop feeding and keep stepping at 60 Hz.
        var time = 1.0
        var sawIdle = false
        while time < 3 {
            time += Self.displayStep
            let output = interpolator.step(to: time, forceIdle: false)
            try #require(output.levels.count == previous.levels.count)
            for (a, b) in zip(previous.levels, output.levels) {
                #expect(abs(a - b) <= 0.15, "jump \(a) → \(b) at t=\(time)")
            }
            if time < 1 + SpectrumInterpolator.staleAfter - 0.1 { #expect(output.isIdle == false) }
            if time > 1 + SpectrumInterpolator.staleAfter + 0.01 { #expect(output.isIdle) }
            sawIdle = sawIdle || output.isIdle
            previous = output
        }
        #expect(sawIdle)
        // After the 0.4 s crossfade no invented spectrum or energy remains.
        #expect(previous.levels.allSatisfy { $0 <= 0.05 })
        #expect(previous.energy <= 0.05)
    }

    @Test func resumesOnNewFrameAfterIdle() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 0
        Self.feed(&interpolator, level: 0.2, from: 0, to: 0.5, seq: &seq)
        let idle = interpolator.step(to: 2, forceIdle: false)
        #expect(idle.isIdle)
        let resumed = Self.feed(&interpolator, level: 1, from: 2, to: 3, seq: &seq)
        #expect(resumed.isIdle == false)
        try #require(resumed.levels.count == Self.bands)
        #expect(resumed.levels.allSatisfy { $0 > 0.9 }, "did not resume: \(resumed.levels)")
    }

    @Test func forceIdleIgnoresFrames() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 0
        let output = Self.feed(&interpolator, level: 1, from: 0, to: 2, seq: &seq, forceIdle: true)
        #expect(output.isIdle)
        try #require(output.levels.count == Self.bands)
        #expect(output.levels.allSatisfy { $0 <= 0.05 })
        #expect(output.energy <= 0.05)
    }

    // MARK: - Sequence handling

    @Test func outOfOrderAndDuplicateFramesIgnored() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 10
        Self.feed(&interpolator, level: 1, from: 0, to: 1, seq: &seq)
        // Older and duplicate sequence numbers carrying silence must not pull the levels down.
        var time = 1.0
        var output = interpolator.step(to: time, forceIdle: false)
        for index in 0..<12 {
            interpolator.receive(Self.frame(UInt32(index % 2 == 0 ? 3 : seq - 1), level: 0), at: time)
            time += Self.displayStep
            output = interpolator.step(to: time, forceIdle: false)
        }
        try #require(output.levels.count == Self.bands)
        #expect(output.levels.allSatisfy { $0 > 0.95 }, "stale frames applied: \(output.levels)")
    }

    @Test func invalidFramesIgnored() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 0
        Self.feed(&interpolator, level: 1, from: 0, to: 1, seq: &seq)
        var wrongVersion = Self.frame(seq, level: 0)
        wrongVersion.v = 99
        var empty = Self.frame(seq + 1, level: 0)
        empty.levels = Data()
        var oversized = Self.frame(seq + 2, level: 0)
        oversized.levels = Data(count: 65)
        var time = 1.0
        var output = interpolator.step(to: time, forceIdle: false)
        for _ in 0..<6 {
            for bad in [wrongVersion, empty, oversized] { interpolator.receive(bad, at: time) }
            time += Self.displayStep
            output = interpolator.step(to: time, forceIdle: false)
        }
        try #require(output.levels.count == Self.bands)
        #expect(output.levels.allSatisfy { $0 > 0.95 }, "invalid frames applied: \(output.levels)")
    }

    /// A restarted helper starts its sequence at 0 again; once the old stream is stale, a lower sequence must be accepted.
    @Test func acceptsSequenceResetAfterStaleGap() throws {
        var interpolator = SpectrumInterpolator()
        var seq: UInt32 = 1_000
        Self.feed(&interpolator, level: 0, from: 0, to: 1, seq: &seq)
        _ = interpolator.step(to: 3, forceIdle: false)
        var restarted: UInt32 = 0
        let output = Self.feed(&interpolator, level: 1, from: 3, to: 4, seq: &restarted)
        #expect(output.isIdle == false)
        try #require(output.levels.count == Self.bands)
        #expect(output.levels.allSatisfy { $0 > 0.9 }, "restarted stream ignored: \(output.levels)")
    }

    // MARK: - Band count

    @Test(arguments: [8, 16, 32])
    func adoptsBandCountOfIncomingFrames(count: Int) throws {
        var interpolator = SpectrumInterpolator()
        _ = interpolator.step(to: 0, forceIdle: false)
        var time = 0.0
        var output = interpolator.step(to: time, forceIdle: false)
        for seq in 1...24 {
            interpolator.receive(Self.frame(UInt32(seq), level: 0.7, bands: count), at: time)
            time += Self.frameInterval
            output = interpolator.step(to: time, forceIdle: false)
            Self.assertSane(output)
        }
        try #require(output.levels.count == count)
        #expect(output.levels.allSatisfy { abs($0 - 0.7) < 0.05 }, "\(output.levels)")
    }

    // MARK: - Robustness

    @Test func outputAlwaysInUnitRange() {
        var interpolator = SpectrumInterpolator()
        var rng = SplitMix64(seed: 0x5EED)
        var time = 0.0
        var seq: UInt32 = 0
        for _ in 0..<2_000 {
            switch rng.next() % 10 {
            case 0: time += 10                               // long sleep
            case 1: time -= 0.05                             // clock going backwards
            case 2: break                                    // zero dt
            default: time += Double(rng.next() % 50) / 1_000
            }
            if rng.next() % 3 == 0 {
                seq += 1
                let levels = (0..<Self.bands).map { _ in Float(rng.next() % 1_000) / 999 }
                interpolator.receive(SpectrumFrame(sequence: seq, levels: levels, rms: levels[0]), at: time)
            }
            let output = interpolator.step(to: time, forceIdle: rng.next() % 7 == 0)
            #expect(output.levels.count == Self.bands)
            Self.assertSane(output)
        }
    }

    @Test(arguments: [0.0, 0.25, 1.0, 7.5, 3_600.0])
    func idleContainsNoInventedAudio(time: Double) {
        var interpolator = SpectrumInterpolator()
        let output = interpolator.step(to: time, forceIdle: false)
        #expect(output.isIdle)
        #expect(output.levels.count == Self.bands)
        #expect(output.levels.allSatisfy { $0 == 0 })
        #expect(output.energy == 0)
    }

    @Test func idleRemainsStationaryWithoutFrames() {
        var interpolator = SpectrumInterpolator()
        let first = interpolator.step(to: 1.5, forceIdle: false)
        let later = interpolator.step(to: 2.5, forceIdle: false)
        #expect(first == later)
    }

    // MARK: - WaveformRenderModel (Task 15)

    @MainActor
    @Test func renderModelForwardsFramesAndGoesIdleWhenStale() throws {
        let model = WaveformRenderModel()
        _ = model.output(at: 0, forceIdle: false)
        for index in 0..<12 {
            let time = Double(index) * Self.frameInterval
            model.receive(Self.frame(UInt32(index + 1), level: 1), at: time)
            _ = model.output(at: time + Self.displayStep, forceIdle: false)
        }
        let live = model.output(at: 0.5, forceIdle: false)
        #expect(live.isIdle == false)
        try #require(live.levels.count == Self.bands)
        #expect(Self.mean(live.levels) > 0.5)

        let forced = model.output(at: 0.52, forceIdle: true)
        #expect(forced.isIdle)

        let stale = model.output(at: 2, forceIdle: false)
        #expect(stale.isIdle)
    }
}

/// Deterministic PRNG for repeatable fuzz-style tests.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
