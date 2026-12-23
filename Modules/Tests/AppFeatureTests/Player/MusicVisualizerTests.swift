import AudioVisualizer
import Testing
@testable import AppFeature

@MainActor
struct MusicVisualizerTests {
    @Test func explicitPauseOverridesLingeringOutput() {
        #expect(!MusicVisualizerInput.isPlaying(state: .paused, hasOutput: true))
        #expect(MusicVisualizerInput.isPlaying(state: .stopped, hasOutput: true))
        #expect(!MusicVisualizerInput.isPlaying(state: .stopped, hasOutput: false))
        #expect(MusicVisualizerInput.isPlaying(state: .playing, hasOutput: false))
    }

    @Test func sharesCaptureAndRejectsLateFramesAfterSwitch() throws {
        var callbacks: [@MainActor @Sendable (SpectrumFrame) -> Void] = []
        var stops = 0
        let session = MusicVisualizerSession { _, callback in
            callbacks.append(callback)
            return { stops += 1 }
        }
        let music = MusicVisualizerInput(source: .appleMusic, processes: [1])
        session.update(music)
        session.update(music)
        #expect(callbacks.count == 1)
        let signal = SpectrumFrame(sequence: 1, levels: [1], rms: 1)
        callbacks[0](signal)
        #expect(session.frame(at: 0)?.levels == signal.levels)
        session.update(.init(source: .spotify, processes: [2]))
        #expect(stops == 1)
        callbacks[0](signal)
        let simulated = try #require(session.frame(at: 0.1))
        #expect(simulated.levels != signal.levels)
        session.update(nil)
        #expect(stops == 2)
        #expect(session.frame(at: 1) == nil)
    }

    @Test func noProcessesSimulatesWithoutStartingCapture() {
        let session = MusicVisualizerSession { _, _ in
            Issue.record("Unexpected tap")
            return {}
        }
        session.update(.init(source: .spotify, processes: []))
        #expect(session.frame(at: 0)?.isValid == true)
    }
}
