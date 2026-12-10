import Testing
import Foundation
@testable import AppFeature

/// `RadioPlaybackController` against a fake `OwnPlaybackClient` and an in-memory catalog.
/// Snapshot delivery is asynchronous, so assertions on `item` wait with `waitUntil` (no sleeps).
@MainActor
struct RadioPlaybackControllerTests {
    private static let stations = (0..<3).map {
        RadioStationRecord(id: SequentialUUIDs.id($0), title: "Station \($0)", url: "https://radio.example.com/\($0)")
    }

    private let playback = FakeOwnPlayback()
    private let library: InMemoryRadioCatalog
    private let controller: RadioPlaybackController

    init() {
        library = InMemoryRadioCatalog(stations: Self.stations, selectedID: Self.stations[1].id)
        controller = RadioPlaybackController(playback: playback.client, catalog: library.catalog)
    }

    private static func request(for station: RadioStationRecord) -> OwnPlaybackRequest {
        OwnPlaybackRequest(owner: .radio(stationID: station.id), url: URL(string: station.url)!, title: station.title)
    }

    private static func snapshot(_ station: RadioStationRecord, phase: OwnPlaybackPhase,
                                 trackInfo: String = "") -> OwnPlaybackSnapshot {
        OwnPlaybackSnapshot(owner: .radio(stationID: station.id), title: station.title, phase: phase,
                            trackInfo: trackInfo, analysisAvailable: true)
    }

    /// Publishes a playing snapshot for the selected station and waits for the controller to apply it.
    private func startPlayingSelected(trackInfo: String = "") async {
        playback.publish(Self.snapshot(Self.stations[1], phase: .playing, trackInfo: trackInfo))
        await waitUntil { controller.item.phase == .playing }
    }

    // MARK: - Selection on launch

    @Test func initialItemIsStoredSelection() {
        #expect(controller.item.id == Self.stations[1].id)
        #expect(controller.item.title == "Station 1")
        #expect(controller.item.streamURL == "https://radio.example.com/1")
        #expect(controller.item.phase == .idle)
    }

    @Test func unknownStoredSelectionFallsBackToFirstStation() {
        let library = InMemoryRadioCatalog(stations: Self.stations, selectedID: UUID())
        let controller = RadioPlaybackController(playback: playback.client, catalog: library.catalog)
        #expect(controller.item.id == Self.stations[0].id)
    }

    @Test func missingStoredSelectionFallsBackToFirstStation() {
        let library = InMemoryRadioCatalog(stations: Self.stations, selectedID: nil)
        let controller = RadioPlaybackController(playback: playback.client, catalog: library.catalog)
        #expect(controller.item.id == Self.stations[0].id)
    }

    // MARK: - Play / pause

    @Test func playSendsRadioRequestForSelectedStation() {
        controller.play()
        #expect(playback.requests == [Self.request(for: Self.stations[1])])
    }

    @Test func pauseStopsPlaybackOwnedByRadio() async {
        await startPlayingSelected()
        controller.pause()
        #expect(playback.stopCount == 1)
    }

    @Test func consecutiveTogglesDoNotWaitForSnapshotStream() {
        controller.toggle()
        #expect(controller.isPlaying)

        controller.toggle()
        #expect(controller.isPlaying == false)
        #expect(playback.requests.count == 1)
        #expect(playback.stopCount == 1)
    }

    @Test func selectingImmediatelyAfterPlayStopsPreviousStation() {
        controller.play()
        controller.select(id: Self.stations[0].id, title: Self.stations[0].title,
                          url: Self.stations[0].url, persistSelection: true)
        #expect(playback.stopCount == 1)
        #expect(playback.current == .idle)
        #expect(controller.isPlaying == false)
    }

    @Test func pauseDoesNotStopNoisePlayback() async {
        playback.publish(OwnPlaybackSnapshot(owner: .noise(trackID: "Rain"), title: "Rain", phase: .playing,
                                             trackInfo: "", analysisAvailable: false))
        await waitUntil { playback.hasSubscribers }
        await drainMainActor()
        controller.pause()
        #expect(playback.stopCount == 0)
    }

    @Test func toggleStartsWhenIdleAndStopsWhenPlaying() async {
        controller.toggle()
        #expect(playback.requests == [Self.request(for: Self.stations[1])])

        await startPlayingSelected()
        controller.toggle()
        #expect(playback.stopCount == 1)
        #expect(playback.requests.count == 1)
    }

    // MARK: - Snapshots

    @Test func playingSnapshotForCurrentStationShowsPlaying() async {
        await startPlayingSelected(trackInfo: "Artist - Song")
        #expect(controller.isPlaying)
        #expect(controller.item.streamInfo == "Artist - Song")
    }

    @Test func snapshotForOtherOwnerMarksStopped() async {
        await startPlayingSelected(trackInfo: "Artist - Song")

        playback.publish(OwnPlaybackSnapshot(owner: .noise(trackID: "Rain"), title: "Rain", phase: .playing,
                                             trackInfo: "", analysisAvailable: false))
        await waitUntil { controller.item.phase == .idle }
        #expect(controller.isPlaying == false)
        #expect(controller.item.streamInfo == "")
        #expect(controller.item.id == Self.stations[1].id)
    }

    @Test func trackInfoAppliesOnlyForCurrentStation() async {
        playback.publish(Self.snapshot(Self.stations[2], phase: .playing, trackInfo: "Elsewhere"))
        await waitUntil { playback.hasSubscribers }
        await drainMainActor()
        #expect(controller.item.streamInfo == "")
        #expect(controller.item.phase == .idle)

        playback.publish(Self.snapshot(Self.stations[1], phase: .playing, trackInfo: "Here"))
        await waitUntil { controller.item.streamInfo == "Here" }
    }

    @Test func failedPhaseShowsNotPlaying() async {
        await startPlayingSelected()
        playback.publish(Self.snapshot(Self.stations[1], phase: .failed))
        await waitUntil { controller.item.phase == .failed }
        #expect(controller.isPlaying == false)
    }

    @Test func reconnectingStillCountsAsPlaying() async {
        await startPlayingSelected()
        playback.publish(Self.snapshot(Self.stations[1], phase: .reconnecting(attempt: 1)))
        await waitUntil { controller.item.phase == .reconnecting(attempt: 1) }
        #expect(controller.isPlaying)
    }

    // MARK: - Station changes

    @Test func nextWhilePlayingSelectsNextAndReplays() async {
        await startPlayingSelected(trackInfo: "Artist - Song")
        controller.next()

        #expect(controller.item.id == Self.stations[2].id)
        #expect(controller.item.title == "Station 2")
        #expect(controller.item.streamInfo == "")
        #expect(library.writes == [Self.stations[2].id])
        #expect(playback.requests.last == Self.request(for: Self.stations[2]))
    }

    @Test func previousWhilePlayingWrapsAndReplays() async {
        let library = InMemoryRadioCatalog(stations: Self.stations, selectedID: Self.stations[0].id)
        let controller = RadioPlaybackController(playback: playback.client, catalog: library.catalog)
        playback.publish(Self.snapshot(Self.stations[0], phase: .playing))
        await waitUntil { controller.item.phase == .playing }

        controller.previous()
        #expect(controller.item.id == Self.stations[2].id)
        #expect(library.writes == [Self.stations[2].id])
        #expect(playback.requests.last == Self.request(for: Self.stations[2]))
    }

    @Test func nextWhileStoppedSelectsWithoutPlaying() {
        controller.next()
        #expect(controller.item.id == Self.stations[2].id)
        #expect(library.writes == [Self.stations[2].id])
        #expect(playback.requests.isEmpty)
    }

    @Test func selectWithoutPersistDoesNotWritePreference() {
        let previewID = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        controller.select(id: previewID, title: "Preview FM", url: "https://preview.example.com/live",
                          persistSelection: false)
        #expect(controller.item.id == previewID)
        #expect(controller.item.title == "Preview FM")
        #expect(controller.item.streamURL == "https://preview.example.com/live")
        #expect(library.writes.isEmpty)
    }

    @Test func selectWithPersistWritesPreference() {
        controller.select(id: Self.stations[0].id, title: "Station 0", url: "https://radio.example.com/0",
                          persistSelection: true)
        #expect(controller.item.id == Self.stations[0].id)
        #expect(library.writes == [Self.stations[0].id])
    }
}
