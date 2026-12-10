import Testing
import Foundation
import ComposableArchitecture
@testable import AppFeature

/// `NoisePlaybackAdapter` keeps background noise's `AudioPlayer` model in step with `OwnPlaybackController`.
@MainActor
struct NoisePlaybackAdapterTests {
    private let transport = FakePlaybackHelperTransport()
    private let controller: OwnPlaybackController
    private let adapter: NoisePlaybackAdapter
    private let item: BackNoisesPlayerItemViewModel

    init() {
        controller = OwnPlaybackController(transport: transport, volume: { 1 }, clock: TestClock(),
                                           makeID: SequentialUUIDs().generator)
        let adapter = NoisePlaybackAdapter(controller: controller)
        self.adapter = adapter
        item = BackNoisesPlayerItemViewModel(player: { adapter })
    }

    @Test func changingTheNoiseTrackWhilePlayingKeepsTheNewTrackPlaying() {
        item.title = BackNoisesTrackManager.Tracks.WhiteNoise.rawValue
        item.url = URL(fileURLWithPath: "/tmp/white.m4a")
        item.isPlaying = true

        item.title = BackNoisesTrackManager.Tracks.SoftRain.rawValue
        item.url = URL(fileURLWithPath: "/tmp/rain.m4a")
        item.isPlaying = true

        #expect(item.isPlaying)
        #expect(controller.snapshot.owner == .noise(trackID: BackNoisesTrackManager.Tracks.SoftRain.rawValue))
        #expect(controller.snapshot.isActive)
        #expect(transport.actions.last(where: { $0 == .play || $0 == .stop }) == .play)
    }

    @Test func radioReplacingNoiseMarksTheNoiseItemStopped() {
        item.url = URL(fileURLWithPath: "/tmp/white.m4a")
        item.isPlaying = true

        controller.play(OwnPlaybackRequest(owner: .radio(stationID: UUID()),
                                           url: URL(string: "https://radio.example.com/live.mp3")!, title: "Jazz FM"))

        #expect(item.isPlaying == false)
        #expect(controller.snapshot.isActive)
        #expect(transport.actions.last(where: { $0 == .play || $0 == .stop }) == .play)
    }
}
