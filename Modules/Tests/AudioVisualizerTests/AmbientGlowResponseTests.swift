import Foundation
import Testing
@testable import AudioVisualizer

struct AmbientGlowResponseTests {
    static func levels(_ level: Float) -> [Float] { .init(repeating: level, count: 24) }

    @Test(arguments: [Float(0.25), 0.75])
    func smallAudioExcursionsStayVisibleAtLowAndHighBaselines(baseline: Float) {
        var response = AmbientGlowResponse()
        response.receive(levels: Self.levels(baseline), energy: 0.1, at: 0)
        let initial = response.output(at: 0, isIdle: false)
        for tick in 1...6 {
            let time = Double(tick) / 30
            response.receive(levels: Self.levels(baseline + 0.04), energy: 0.1, at: time)
            _ = response.output(at: time, isIdle: false)
        }
        let brighter = response.output(at: 0.2, isIdle: false)
        #expect(initial.allSatisfy { abs($0 - 0.2) < 0.001 })
        #expect(zip(initial, brighter).allSatisfy { $1 - $0 > 0.12 && $1 < 0.8 })
    }

    @Test func rmsChangesDriveBrightnessEvenWithStationaryHighBands() {
        var response = AmbientGlowResponse()
        response.receive(levels: Self.levels(0.7), energy: 0.1, at: 0)
        let initial = response.output(at: 0, isIdle: false)
        for tick in 1...6 {
            let time = Double(tick) / 30
            response.receive(levels: Self.levels(0.7), energy: 0.2, at: time)
            _ = response.output(at: time, isIdle: false)
        }
        let brighter = response.output(at: 0.2, isIdle: false)
        #expect(zip(initial, brighter).allSatisfy { $1 - $0 > 0.12 })
        for tick in 7...360 {
            let time = Double(tick) / 30
            response.receive(levels: Self.levels(0.7), energy: 0.2, at: time)
            _ = response.output(at: time, isIdle: false)
        }
        #expect(response.output(at: 12, isIdle: false).allSatisfy { abs($0 - 0.2) < 0.01 })
    }

    @Test func constantInputIsStaticWithoutInventedPulses() {
        var response = AmbientGlowResponse()
        response.receive(levels: Self.levels(0.85), energy: 0.4, at: 0)
        let first = response.output(at: 0, isIdle: false)
        #expect(first.allSatisfy { abs($0 - 0.2) < 0.001 })
        for tick in 1...90 {
            let time = Double(tick) / 30
            response.receive(levels: Self.levels(0.85), energy: 0.4, at: time)
            #expect(response.output(at: time, isIdle: false) == first)
        }
    }

    @Test func idleSilenceAndResetClearThePreviousBaseline() {
        var response = AmbientGlowResponse()
        response.receive(levels: Self.levels(0.2), energy: 0.1, at: 0)
        #expect(response.output(at: 0, isIdle: false).allSatisfy { $0 > 0 })
        #expect(response.output(at: 0.1, isIdle: true) == [0, 0, 0])
        response.receive(levels: Self.levels(0.8), energy: 0.7, at: 0.2)
        #expect(response.output(at: 0.2, isIdle: false).allSatisfy { abs($0 - 0.2) < 0.001 })
        response.reset()
        #expect(response.output(at: 0.3, isIdle: false) == [0, 0, 0])
        response.receive(levels: Self.levels(0), energy: 0, at: 0.4)
        #expect(response.output(at: 0.4, isIdle: false) == [0, 0, 0])
    }

    @Test func invalidOrBackwardTimeCannotCorruptTheResponse() {
        var response = AmbientGlowResponse()
        response.receive(levels: Self.levels(0.6), energy: 0.1, at: 10)
        let first = response.output(at: 10, isIdle: false)
        #expect(first.allSatisfy { $0 > 0 })
        response.receive(levels: Self.levels(1), energy: 1, at: .nan)
        response.receive(levels: Self.levels(1), energy: 1, at: 5)
        #expect(response.output(at: 10, isIdle: false) == first)
        #expect(response.output(at: .infinity, isIdle: false) == first)
        response.receive(levels: [.nan, .infinity, -.infinity, 4], energy: .nan, at: 10.1)
        #expect(response.output(at: 10.1, isIdle: false).allSatisfy { $0.isFinite && (0...1).contains($0) })
        #expect(response.output(at: 11, isIdle: false) == [0, 0, 0])
    }

    @Test func silenceDoesNotSeedTheBaselineForTheFirstMusicSample() {
        var response = AmbientGlowResponse()
        response.receive(levels: Self.levels(0), energy: 0, at: 0)
        #expect(response.output(at: 0, isIdle: false) == [0, 0, 0])
        response.receive(levels: Self.levels(0.85), energy: 0.3, at: 0.04)
        #expect(response.output(at: 0.04, isIdle: false).allSatisfy { abs($0 - 0.2) < 0.001 })
    }

    @Test func aNewSampleAfterAGapStartsAtItsOwnBaseline() {
        var response = AmbientGlowResponse()
        response.receive(levels: Self.levels(0.1), energy: 0.02, at: 0)
        _ = response.output(at: 0, isIdle: false)
        response.receive(levels: Self.levels(0.85), energy: 0.7, at: 1)
        #expect(response.output(at: 1, isIdle: false).allSatisfy { abs($0 - 0.2) < 0.001 })
    }

    @Test @MainActor func rejectedFramesCannotDriveTheAdaptiveResponse() {
        let model = WaveformRenderModel()
        model.receive(SpectrumFrame(sequence: 10, levels: Self.levels(0.7), rms: 0.1), at: 0)
        let before = model.glowOutput(at: 0, forceIdle: false)
        model.receive(SpectrumFrame(sequence: 9, levels: Self.levels(1), rms: 1), at: 0.1)
        #expect(model.glowOutput(at: 0.1, forceIdle: false).opacityLevels == before.opacityLevels)
        #expect(before.opacityLevels.allSatisfy { $0 > 0 })
    }

    @Test @MainActor func renderModelResetAndBufferingClearAdaptiveState() {
        let model = WaveformRenderModel()
        model.receive(SpectrumFrame(sequence: 1, levels: Self.levels(0.7), rms: 0.1), at: 0)
        #expect(model.glowOutput(at: 0, forceIdle: false).opacityLevels.allSatisfy { $0 > 0 })
        #expect(model.glowOutput(at: 0.1, forceIdle: true).opacityLevels == [0, 0, 0])
        model.reset()
        model.receive(SpectrumFrame(sequence: 1, levels: Self.levels(0.2), rms: 0.8), at: 0.2)
        #expect(model.glowOutput(at: 0.2, forceIdle: false).opacityLevels.allSatisfy { abs($0 - 0.2) < 0.001 })
    }
}
