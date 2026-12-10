import AVFoundation
import Testing
@testable import AppFeature

struct PlaybackSpectrumTapTests {
    @Test(arguments: [(0, false), (0, true), (1, false)])
    func mixedOutputDoesNotRequireLoadedTracks(audioTrackCount: Int, timedOut: Bool) {
        #expect(SpectrumTapPlan.decide(audioTrackCount: audioTrackCount, timedOut: timedOut,
                                     supportsMixedOutput: true) == .mixedOutput)
    }

    @Test func legacyTapStillRequiresAnAudioTrack() {
        #expect(SpectrumTapPlan.decide(audioTrackCount: 0, timedOut: false,
                                     supportsMixedOutput: false) == .unavailable)
        #expect(SpectrumTapPlan.decide(audioTrackCount: 1, timedOut: false,
                                     supportsMixedOutput: false) == .install)
    }

    @MainActor @Test func mixedTapTargetsAllPlayerItemTracks() throws {
        guard #available(macOS 27, *) else { return }
        let tap = PlaybackSpectrumTap(onFrame: { _ in })
        defer { tap.invalidate() }
        let mix = try #require(tap.makeMixedAudioMix())
        let parameters = try #require(mix.inputParameters.first)
        #expect(mix.inputParameters.count == 1)
        // AVAudioMixInputParametersTrackMixID is zero; the no-track initializer selects it.
        #expect(parameters.trackID == AVMutableAudioMixInputParameters().trackID)
        #expect(parameters.trackID == 0)
        #expect(parameters.audioTapProcessor != nil)
    }
}
