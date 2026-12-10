import Testing
@testable import AudioVisualizer

struct WaveformRenderModelTests {
    @Test @MainActor func resetAcceptsNewStationSequenceImmediately() {
        let model = WaveformRenderModel()
        model.receive(SpectrumFrame(sequence: 100, levels: [Float](repeating: 0.1, count: 24), rms: 0.1), at: 0)
        model.reset()
        model.receive(SpectrumFrame(sequence: 1, levels: [Float](repeating: 0.9, count: 24), rms: 0.9), at: 0.1)
        _ = model.output(at: 0.1, forceIdle: false)
        let output = model.output(at: 0.5, forceIdle: false)
        #expect(output.isIdle == false)
        #expect(output.levels.allSatisfy { $0 > 0.8 })
    }
}
