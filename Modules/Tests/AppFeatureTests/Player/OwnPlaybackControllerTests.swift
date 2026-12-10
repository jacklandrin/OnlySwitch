import Testing
import Foundation
import AudioVisualizer
import ComposableArchitecture
@testable import AppFeature

/// `OwnPlaybackController` executes the state machine's effects against a fake helper transport.
/// Time is a `TestClock`; asynchronous hops are awaited with `waitUntil`, never with sleeps.
@MainActor
struct OwnPlaybackControllerTests {
    private static let stationID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private static let radioURL = URL(string: "https://radio.example.com/live.mp3")!
    private static let radio = OwnPlaybackRequest(owner: .radio(stationID: stationID), url: radioURL, title: "Jazz FM")
    private static let noise = OwnPlaybackRequest(owner: .noise(trackID: "Rain"),
                                                  url: URL(fileURLWithPath: "/tmp/rain.m4a"), title: "Rain")

    private let transport = FakePlaybackHelperTransport()
    private let clock = TestClock()
    private let controller: OwnPlaybackController

    init() {
        controller = OwnPlaybackController(transport: transport, volume: { 0.4 }, clock: clock,
                                           makeID: SequentialUUIDs().generator)
    }

    private func id(_ index: Int) -> UUID { SequentialUUIDs.id(index) }

    private func event(_ phase: PlaybackHelperEvent.Phase, _ playbackID: UUID) -> PlaybackHelperEvent {
        PlaybackHelperEvent(phase: phase, playbackID: playbackID)
    }

    private func frame(_ sequence: UInt32, level: Float = 0.5) -> SpectrumFrame {
        SpectrumFrame(sequence: sequence, levels: [Float](repeating: level, count: 24), rms: level)
    }

    /// Plays radio and drives it to `.playing`, then forgets the commands sent so far.
    private func startPlayingRadio() {
        controller.play(Self.radio)
        transport.emit(event(.playing, id(0)))
        transport.commands.removeAll()
    }

    // MARK: - Commands

    @Test func playSendsPlayThenVisibilityAndVolume() throws {
        controller.play(Self.radio)

        #expect(transport.startCount == 1)
        #expect(transport.actions == [.play, .visible, .volume])
        let play = try #require(transport.playCommands.first)
        #expect(play.url == Self.radioURL.absoluteString)
        #expect(play.isNoise == false)
        #expect(play.playbackID == id(0))
        #expect(transport.visibilityCommands == [false])
        #expect(transport.commands.last?.volume == 0.4)
        #expect(controller.snapshot.phase == .connecting)
        #expect(controller.snapshot.owner == .radio(stationID: Self.stationID))
    }

    @Test func noisePlaySetsNoiseFlag() throws {
        controller.play(Self.noise)
        let play = try #require(transport.playCommands.first)
        #expect(play.isNoise == true)
    }

    @Test func playWithLiveSpectrumSubscriberRequestsAnalysis() {
        let subscription = controller.spectrum()
        controller.play(Self.radio)
        #expect(transport.visibilityCommands.last == true)
        _ = subscription
    }

    @Test func setVolumeForwardsToHelper() {
        startPlayingRadio()
        controller.setVolume(0.7)
        #expect(transport.commands.map(\.action) == [.volume])
        #expect(transport.commands.first?.volume == 0.7)
    }

    @Test func stopSendsStopAndGoesIdle() {
        startPlayingRadio()
        controller.stop()
        #expect(transport.actions == [.stop])
        #expect(controller.snapshot == .idle)
    }

    @Test func failedHelperStartLeavesPlaybackFailed() {
        transport.startSucceeds = false
        controller.play(Self.radio)
        #expect(transport.startCount == 1)
        #expect(transport.playCommands.isEmpty)
        #expect(controller.snapshot.isActive == false)
    }

    // MARK: - Analysis demand

    @Test func firstSpectrumSubscriberEnablesAnalysisLastDisables() async {
        startPlayingRadio()
        let first = controller.spectrum()
        let second = controller.spectrum()
        #expect(controller.spectrumDemand == 2)
        #expect(transport.visibilityCommands == [true])

        let firstConsumer = Task { for await _ in first {} }
        let secondConsumer = Task { for await _ in second {} }
        firstConsumer.cancel()
        await firstConsumer.value
        await waitUntil { controller.spectrumDemand == 1 }
        #expect(transport.visibilityCommands == [true])

        secondConsumer.cancel()
        await secondConsumer.value
        await waitUntil { controller.spectrumDemand == 0 }
        #expect(transport.visibilityCommands == [true, false])
    }

    @Test func spectrumFramesFanOutToAllSubscribers() async throws {
        startPlayingRadio()
        var first = controller.spectrum().makeAsyncIterator()
        var second = controller.spectrum().makeAsyncIterator()

        transport.emit(PlaybackHelperEvent(spectrum: frame(1), playbackID: id(0)))

        let firstFrame = try #require(await first.next())
        let secondFrame = try #require(await second.next())
        #expect(firstFrame == frame(1))
        #expect(secondFrame == frame(1))
    }

    @Test func slowSpectrumSubscriberGetsNewestFrameOnly() async throws {
        startPlayingRadio()
        var iterator = controller.spectrum().makeAsyncIterator()

        transport.emit(PlaybackHelperEvent(spectrum: frame(1, level: 0.2), playbackID: id(0)))
        transport.emit(PlaybackHelperEvent(spectrum: frame(2, level: 0.9), playbackID: id(0)))

        let received = try #require(await iterator.next())
        #expect(received == frame(2, level: 0.9))
    }

    // MARK: - Snapshots

    @Test func snapshotsStreamYieldsCurrentFirst() async throws {
        var iterator = controller.snapshots().makeAsyncIterator()
        let first = try #require(await iterator.next())
        #expect(first == .idle)
    }

    @Test func helperEventsUpdateSnapshotsStream() async throws {
        var iterator = controller.snapshots().makeAsyncIterator()
        _ = try #require(await iterator.next())

        controller.play(Self.radio)
        transport.emit(event(.buffering, id(0)))
        transport.emit(PlaybackHelperEvent(trackInfo: "Artist - Song", playbackID: id(0)))
        transport.emit(event(.playing, id(0)))

        let latest = try #require(await iterator.next())
        #expect(latest.phase == .playing)
        #expect(latest.trackInfo == "Artist - Song")
        #expect(latest.owner == .radio(stationID: Self.stationID))
        #expect(controller.snapshot == latest)
    }

    @Test func staleHelperEventsDoNotReachSnapshots() {
        controller.play(Self.radio)
        controller.play(Self.noise)
        transport.emit(PlaybackHelperEvent(phase: .playing, trackInfo: "Old", playbackID: id(0)))
        #expect(controller.snapshot.phase == .connecting)
        #expect(controller.snapshot.trackInfo == "")
    }

    // MARK: - Reconnect and restart

    @Test func reconnectFiresAfterClockAdvance() async {
        startPlayingRadio()
        transport.emit(event(.failed, id(0)))
        #expect(controller.snapshot.phase == .reconnecting(attempt: 1))

        await drainMainActor() // let the sleeper register before advancing
        await clock.advance(by: .milliseconds(999))
        await drainMainActor()
        #expect(transport.playCommands.isEmpty)

        await clock.advance(by: .milliseconds(1))
        await waitUntil { transport.playCommands.count == 1 }
        #expect(transport.playCommands.first?.playbackID == id(1))
        #expect(transport.playCommands.first?.url == Self.radioURL.absoluteString)
    }

    @Test func stopCancelsPendingReconnect() async {
        startPlayingRadio()
        transport.emit(event(.failed, id(0)))
        #expect(controller.snapshot.phase == .reconnecting(attempt: 1))
        controller.stop()
        transport.commands.removeAll()

        await clock.advance(by: .seconds(30))
        await drainMainActor()
        #expect(transport.playCommands.isEmpty)
        #expect(controller.snapshot == .idle)
    }

    @Test func terminationRestartsHelperAndResendsPlay() {
        startPlayingRadio()
        transport.simulateCrash()

        #expect(transport.startCount == 2)
        #expect(transport.playCommands.count == 1)
        #expect(transport.playCommands.first?.playbackID == id(1))
        #expect(transport.playCommands.first?.url == Self.radioURL.absoluteString)
        #expect(controller.snapshot.isActive)
    }

    @Test func helperIdentityComesFromTransport() {
        controller.play(Self.radio)
        #expect(controller.helperIdentity != nil)
        #expect(controller.helperIdentity == transport.identity)
    }

    // MARK: - Exclusivity

    @Test func ownerReplacedCallbackFires() {
        var replaced: [OwnPlaybackOwner] = []
        controller.onOwnerReplaced = { replaced.append($0) }
        controller.play(Self.radio)
        controller.play(Self.noise)
        #expect(replaced == [.radio(stationID: Self.stationID)])
        #expect(controller.snapshot.owner == .noise(trackID: "Rain"))
    }

    @Test func stoppingFromReplacementCallbackLeavesHelperStopped() {
        controller.play(Self.radio)
        var replaced: [OwnPlaybackOwner] = []
        controller.onOwnerReplaced = { owner in
            replaced.append(owner)
            controller.stop()
        }

        controller.play(Self.noise)

        #expect(replaced == [Self.radio.owner])
        #expect(controller.snapshot == .idle)
        #expect(transport.actions.last == .stop)
    }

    @Test func playingFromReplacementCallbackKeepsLatestOwnerAndCommandTogether() {
        controller.play(Self.radio)
        var replaced: [OwnPlaybackOwner] = []
        controller.onOwnerReplaced = { owner in
            replaced.append(owner)
            if owner == Self.radio.owner { controller.play(Self.radio) }
        }

        controller.play(Self.noise)

        #expect(replaced == [Self.radio.owner, Self.noise.owner])
        #expect(controller.snapshot.owner == Self.radio.owner)
        #expect(transport.playCommands.last?.url == Self.radio.url.absoluteString)
        #expect(transport.playCommands.last?.playbackID == id(2))
    }

    // MARK: - Mixer notifications

    @Test func mixerNotificationPostedOnTransitionsOnly() async {
        let posts = TestMutex(0)
        let observer = NotificationCenter.default.addObserver(forName: .ownPlaybackStateChanged,
                                                              object: controller, queue: nil) { _ in
            posts.withLock { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        controller.play(Self.radio)
        #expect(posts.withLock { $0 } == 1)

        transport.emit(event(.playing, id(0)))
        #expect(posts.withLock { $0 } == 2)

        transport.emit(event(.playing, id(0)))
        transport.emit(PlaybackHelperEvent(trackInfo: "Song", playbackID: id(0)))
        #expect(posts.withLock { $0 } == 2)

        await drainMainActor() // let the sleeper register before advancing
        await clock.advance(by: .seconds(1))
        await waitUntil { posts.withLock { $0 } == 3 }

        await clock.advance(by: .seconds(5))
        await drainMainActor()
        #expect(posts.withLock { $0 } == 3)
    }

    // MARK: - Visualizer lifecycle

    @Test func togglingVisualizerDemandDoesNotStopOrRestartPlayback() async {
        startPlayingRadio()
        let frames = controller.spectrum()
        let consumer = Task { for await _ in frames {} }
        #expect(transport.visibilityCommands == [true])

        consumer.cancel()
        await consumer.value
        await waitUntil { controller.spectrumDemand == 0 }
        #expect(transport.visibilityCommands == [true, false])
        #expect(transport.actions == [.visible, .visible])
        #expect(controller.snapshot.phase == .playing)
    }

    // MARK: - Client

    @Test func noopClientReportsIdle() {
        #expect(OwnPlaybackClient.noop.snapshot() == .idle)
    }
}
