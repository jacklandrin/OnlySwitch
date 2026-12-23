import Testing
import AudioVisualizer

struct MusicSpectrumTests {
    @Test func selectsPlayingSourceWithAppleMusicPriority() {
        #expect(MusicSpectrumSource.select(appleMusic: false, spotify: false) == nil)
        #expect(MusicSpectrumSource.select(appleMusic: true, spotify: false) == .appleMusic)
        #expect(MusicSpectrumSource.select(appleMusic: false, spotify: true) == .spotify)
        #expect(MusicSpectrumSource.select(appleMusic: true, spotify: true) == .appleMusic)
    }

    @Test func simulatesImmediatelyUntilCaptureDeliversAudio() throws {
        var spectrum = MusicSpectrum()
        let initial = spectrum.next(nil, at: 0)
        let following = spectrum.next(nil, at: 0.1)
        let first = try #require(initial)
        let second = try #require(following)
        #expect(first.isValid)
        #expect(first.levels.contains { $0 > 0 })
        #expect(second.seq > first.seq)
        #expect(second.levels != first.levels)
    }

    @Test(arguments: [false, true])
    func fallsBackHalfASecondAfterLastSignalAndRecovers(silentFrames: Bool) throws {
        var spectrum = MusicSpectrum()
        let signal = SpectrumFrame(sequence: 950, levels: [0.2, 0.9, 0], rms: 0.4)
        let silence = SpectrumFrame(sequence: 951, levels: [0, 0, 0], rms: 0)
        let gap = silentFrames ? silence : nil
        let captured = spectrum.next(signal, at: 1)
        let first = try #require(captured)
        #expect(first.levels == signal.levels)
        #expect(first.rms == signal.rms)
        #expect(first.seq != signal.seq)

        let briefGap = spectrum.next(gap, at: 1.499)
        if let briefGap {
            #expect(briefGap.levels.allSatisfy { $0 == 0 })
            #expect(briefGap.rms == 0)
            #expect(briefGap.seq > first.seq)
        }
        let timeout = spectrum.next(gap, at: 1.5)
        let fallback = try #require(timeout)
        #expect(fallback.isValid)
        #expect(fallback.levels.contains { $0 > 0 })
        #expect(fallback.seq > (briefGap?.seq ?? first.seq))

        let restarted = SpectrumFrame(sequence: 0, levels: [0, 0.1, 0.8], rms: 0.6)
        let resumed = spectrum.next(restarted, at: 1.6)
        let recovered = try #require(resumed)
        #expect(recovered.seq > fallback.seq)
        #expect(recovered.levels == restarted.levels)
        #expect(recovered.rms == restarted.rms)
    }
}
