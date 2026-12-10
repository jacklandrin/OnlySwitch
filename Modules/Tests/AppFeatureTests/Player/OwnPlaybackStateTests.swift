import Testing
import Foundation
@testable import AppFeature

/// The pure own-playback state machine. IDs come from `SequentialUUIDs` (id0, id1, …) and time is
/// passed explicitly as offsets from a fixed `ContinuousClock.Instant`; nothing sleeps.
struct OwnPlaybackStateTests {
    private let origin = ContinuousClock.now
    private static let stationID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private static let otherStationID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    private static let radioURL = URL(string: "https://radio.example.com/live.mp3")!
    private static let noiseURL = URL(fileURLWithPath: "/tmp/rain.m4a")
    private static let radio = OwnPlaybackRequest(owner: .radio(stationID: stationID), url: radioURL, title: "Jazz FM")
    private static let otherRadio = OwnPlaybackRequest(owner: .radio(stationID: otherStationID),
                                                      url: URL(string: "https://radio.example.com/other.aac")!,
                                                      title: "Other FM")
    private static let noise = OwnPlaybackRequest(owner: .noise(trackID: "Rain"), url: noiseURL, title: "Rain")

    private func id(_ index: Int) -> UUID { SequentialUUIDs.id(index) }

    private func at(_ seconds: Int) -> ContinuousClock.Instant {
        origin.advanced(by: .seconds(seconds))
    }

    private func makeState() -> OwnPlaybackState {
        OwnPlaybackState(makeID: SequentialUUIDs().generator)
    }

    private func event(_ phase: PlaybackHelperEvent.Phase, _ playbackID: UUID) -> OwnPlaybackInput {
        .helperEvent(.init(playbackID: playbackID, phase: phase))
    }

    /// Plays `request` and drives it to `.playing` at `t0`.
    private func playingState(_ request: OwnPlaybackRequest = radio) -> OwnPlaybackState {
        var state = makeState()
        _ = state.reduce(.play(request), now: at(0))
        _ = state.reduce(event(.playing, id(0)), now: at(0))
        return state
    }

    private func sentActions(_ effects: [OwnPlaybackEffect]) -> [PlaybackHelperCommand.Action] {
        effects.compactMap { effect in
            if case let .send(action, _, _, _) = effect { action } else { nil }
        }
    }

    private func sentPlayIDs(_ effects: [OwnPlaybackEffect]) -> [UUID?] {
        effects.compactMap { effect in
            if case let .send(.play, _, _, playbackID) = effect { playbackID } else { nil }
        }
    }

    private func scheduledReconnects(_ effects: [OwnPlaybackEffect]) -> [Duration] {
        effects.compactMap { effect in
            if case let .scheduleReconnect(after, _) = effect { after } else { nil }
        }
    }

    // MARK: - Starting

    @Test func playFromIdleStartsHelperAndSendsPlay() {
        var state = makeState()
        let effects = state.reduce(.play(Self.radio), now: at(0))
        #expect(effects == [
            .startHelperIfNeeded,
            .send(.play, url: Self.radioURL, isNoise: false, playbackID: id(0)),
            .notifyMixer
        ])
        #expect(state.snapshot.owner == .radio(stationID: Self.stationID))
        #expect(state.snapshot.title == "Jazz FM")
        #expect(state.snapshot.phase == .connecting)
        #expect(state.playbackID == id(0))
        #expect(state.request == Self.radio)
    }

    @Test func playingNoiseSendsNoiseFlag() {
        var state = makeState()
        let effects = state.reduce(.play(Self.noise), now: at(0))
        #expect(effects.contains(.send(.play, url: Self.noiseURL, isNoise: true, playbackID: id(0))))
    }

    @Test(arguments: [
        (OwnPlaybackPhase.idle, false), (.connecting, true), (.buffering, true), (.playing, true),
        (.reconnecting(attempt: 2), true), (.failed, false)
    ])
    func snapshotIsActiveOnlyWhilePlaybackIsWanted(phase: OwnPlaybackPhase, expected: Bool) {
        let snapshot = OwnPlaybackSnapshot(owner: .radio(stationID: Self.stationID), title: "Jazz FM",
                                           phase: phase, trackInfo: "", analysisAvailable: false)
        #expect(snapshot.isActive == expected)
    }

    // MARK: - Exclusivity

    @Test func playingAnotherOwnerReplacesPrevious() throws {
        var state = playingState(Self.radio)
        let effects = state.reduce(.play(Self.noise), now: at(1))
        let first = try #require(effects.first)
        #expect(first == .ownerReplaced(.radio(stationID: Self.stationID)))
        #expect(effects.contains(.send(.play, url: Self.noiseURL, isNoise: true, playbackID: id(1))))
        #expect(state.snapshot.owner == .noise(trackID: "Rain"))
        #expect(state.snapshot.phase == .connecting)
    }

    @Test func radioStartingStopsNoiseOwner() {
        var state = playingState(Self.noise)
        let effects = state.reduce(.play(Self.radio), now: at(1))
        #expect(effects.contains(.ownerReplaced(.noise(trackID: "Rain"))))
        #expect(state.snapshot.owner == .radio(stationID: Self.stationID))
    }

    @Test func switchingStationsUnderSameOwnerKindReportsReplacement() {
        var state = playingState(Self.radio)
        let effects = state.reduce(.play(Self.otherRadio), now: at(1))
        #expect(effects.contains(.ownerReplaced(.radio(stationID: Self.stationID))))
        #expect(state.snapshot.owner == .radio(stationID: Self.otherStationID))
    }

    @Test func replayingSameOwnerIsNotAReplacement() {
        var state = playingState(Self.radio)
        let effects = state.reduce(.play(Self.radio), now: at(1))
        let replacements = effects.filter { if case .ownerReplaced = $0 { true } else { false } }
        #expect(replacements.isEmpty)
        #expect(sentPlayIDs(effects) == [id(1)])
    }

    // MARK: - Stale events

    @Test func staleEventsAreIgnored() throws {
        var state = makeState()
        _ = state.reduce(.play(Self.radio), now: at(0))
        _ = state.reduce(.play(Self.otherRadio), now: at(1))
        try #require(state.playbackID == id(1))
        let before = state

        let effects = state.reduce(.helperEvent(.init(playbackID: id(0), phase: .playing, trackInfo: "Old song",
                                                       analysisAvailable: true)), now: at(2))
        #expect(effects.isEmpty)
        #expect(state == before)
    }

    @Test func staleReconnectTimerIsIgnored() throws {
        var state = playingState()
        _ = state.reduce(event(.failed, id(0)), now: at(1))
        try #require(state.snapshot.phase == .reconnecting(attempt: 1))
        _ = state.reduce(.stop, now: at(2))
        try #require(state.snapshot == .idle)

        let effects = state.reduce(.reconnectTimerFired(playbackID: id(0)), now: at(3))
        #expect(effects.isEmpty)
        #expect(state.snapshot == .idle)
    }

    // MARK: - Phases and mixer notifications

    @Test func bufferingThenPlayingTransitionsAndNotifiesOnce() {
        var state = makeState()
        _ = state.reduce(.play(Self.radio), now: at(0))
        _ = state.reduce(event(.buffering, id(0)), now: at(0))
        #expect(state.snapshot.phase == .buffering)

        let playing = state.reduce(event(.playing, id(0)), now: at(1))
        #expect(state.snapshot.phase == .playing)
        #expect(playing == [.notifyMixer, .notifyMixerAfterAudioStarts])

        let repeated = state.reduce(event(.playing, id(0)), now: at(2))
        #expect(repeated.isEmpty)
    }

    @Test func connectingEventKeepsConnectingPhase() {
        var state = makeState()
        _ = state.reduce(.play(Self.radio), now: at(0))
        let effects = state.reduce(event(.connecting, id(0)), now: at(0))
        #expect(state.snapshot.phase == .connecting)
        #expect(effects.isEmpty)
    }

    // MARK: - Reconnect

    @Test func radioFailureSchedulesReconnectWithBackoff() {
        var state = playingState()
        let failed = state.reduce(event(.failed, id(0)), now: at(1))
        #expect(state.snapshot.phase == .reconnecting(attempt: 1))
        #expect(failed.contains(.scheduleReconnect(after: .seconds(1), playbackID: id(0))))
        #expect(state.snapshot.owner == .radio(stationID: Self.stationID))
        #expect(state.snapshot.isActive)

        let fired = state.reduce(.reconnectTimerFired(playbackID: id(0)), now: at(2))
        #expect(fired.contains(.send(.play, url: Self.radioURL, isNoise: false, playbackID: id(1))))
        #expect(state.playbackID == id(1))

        let failedAgain = state.reduce(event(.failed, id(1)), now: at(3))
        #expect(state.snapshot.phase == .reconnecting(attempt: 2))
        #expect(failedAgain.contains(.scheduleReconnect(after: .seconds(2), playbackID: id(1))))
    }

    @Test(arguments: [PlaybackHelperEvent.Phase.stalled, .ended])
    func stalledAndEndedAlsoReconnectRadio(phase: PlaybackHelperEvent.Phase) {
        var state = playingState()
        let effects = state.reduce(event(phase, id(0)), now: at(1))
        #expect(state.snapshot.phase == .reconnecting(attempt: 1))
        #expect(effects.contains(.scheduleReconnect(after: .seconds(1), playbackID: id(0))))
    }

    @Test func reconnectExhaustionEndsFailed() {
        var state = playingState()
        var delays: [Duration] = []
        var last: [OwnPlaybackEffect] = []
        for attempt in 0...StreamReconnectPolicy.delays.count {
            last = state.reduce(event(.failed, id(attempt)), now: at(attempt * 20 + 1))
            delays += scheduledReconnects(last)
            if attempt < StreamReconnectPolicy.delays.count {
                _ = state.reduce(.reconnectTimerFired(playbackID: id(attempt)), now: at(attempt * 20 + 2))
            }
        }
        #expect(delays == StreamReconnectPolicy.delays)
        #expect(state.snapshot.phase == .failed)
        #expect(state.snapshot.isActive == false)
        #expect(sentActions(last).contains(.stop))
        #expect(last.contains(.notifyMixer))
        #expect(scheduledReconnects(last).isEmpty)
    }

    @Test func stablePlaybackResetsReconnectAttempts() {
        var state = makeState()
        _ = state.reduce(.play(Self.radio), now: at(0))
        _ = state.reduce(event(.failed, id(0)), now: at(1))
        _ = state.reduce(.reconnectTimerFired(playbackID: id(0)), now: at(2))
        _ = state.reduce(event(.playing, id(1)), now: at(3))
        _ = state.reduce(.stableTick(now: at(33)), now: at(33))

        let effects = state.reduce(event(.failed, id(1)), now: at(34))
        #expect(scheduledReconnects(effects) == [.seconds(1)])
        #expect(state.snapshot.phase == .reconnecting(attempt: 1))
    }

    @Test func shortPlaybackKeepsBackoffProgress() {
        var state = makeState()
        _ = state.reduce(.play(Self.radio), now: at(0))
        _ = state.reduce(event(.failed, id(0)), now: at(1))
        _ = state.reduce(.reconnectTimerFired(playbackID: id(0)), now: at(2))
        _ = state.reduce(event(.playing, id(1)), now: at(3))
        _ = state.reduce(.stableTick(now: at(32)), now: at(32))

        let effects = state.reduce(event(.failed, id(1)), now: at(33))
        #expect(scheduledReconnects(effects) == [.seconds(2)])
    }

    @Test func noiseFailureDoesNotReconnect() {
        var state = playingState(Self.noise)
        let effects = state.reduce(event(.failed, id(0)), now: at(1))
        #expect(state.snapshot.phase == .failed)
        #expect(scheduledReconnects(effects).isEmpty)
        #expect(effects.contains(.notifyMixer))
    }

    // MARK: - Helper crashes

    @Test func helperTerminationWhileActiveRestartsWithinLimit() {
        var state = playingState()
        for restart in 1...StreamReconnectPolicy.helperRestartLimit {
            let effects = state.reduce(.helperTerminated, now: at(restart))
            #expect(effects.contains(.startHelperIfNeeded))
            #expect(effects.contains(.send(.play, url: Self.radioURL, isNoise: false, playbackID: id(restart))))
            #expect(state.snapshot.isActive)
        }

        let denied = state.reduce(.helperTerminated, now: at(10))
        #expect(state.snapshot.phase == .failed)
        #expect(sentPlayIDs(denied).isEmpty)
        #expect(denied.contains(.notifyMixer))
    }

    @Test func helperRestartsRecoverAfterRateLimitWindow() {
        var state = playingState()
        for restart in 1...StreamReconnectPolicy.helperRestartLimit {
            _ = state.reduce(.helperTerminated, now: at(restart))
        }
        let effects = state.reduce(.helperTerminated, now: at(62))
        #expect(effects.contains(.startHelperIfNeeded))
        #expect(state.snapshot.isActive)
    }

    @Test func helperTerminationWhileIdleOnlyNotifies() {
        var state = makeState()
        let effects = state.reduce(.helperTerminated, now: at(0))
        #expect(effects == [.notifyMixer])
        #expect(state.snapshot == .idle)
    }

    // MARK: - Sleep / wake

    @Test func wakeWhileRadioActiveSchedulesReconnect() {
        var state = playingState()
        let effects = state.reduce(.systemDidWake, now: at(100))
        #expect(effects.contains(.scheduleReconnect(after: .seconds(2), playbackID: id(0))))
        #expect(state.snapshot.isActive)
    }

    @Test func wakeWhileIdleDoesNothing() {
        var state = makeState()
        let effects = state.reduce(.systemDidWake, now: at(0))
        #expect(effects.isEmpty)
        #expect(state.snapshot == .idle)
    }

    @Test func wakeWhileNoisePlaysDoesNotReconnect() throws {
        var state = playingState(Self.noise)
        try #require(state.snapshot.phase == .playing)
        let effects = state.reduce(.systemDidWake, now: at(100))
        #expect(scheduledReconnects(effects).isEmpty)
        #expect(state.snapshot.phase == .playing)
    }

    // MARK: - Stop

    @Test func stopCancelsReconnectAndGoesIdle() throws {
        var state = playingState()
        _ = state.reduce(event(.failed, id(0)), now: at(1))
        try #require(state.snapshot.phase == .reconnecting(attempt: 1))

        let effects = state.reduce(.stop, now: at(2))
        #expect(effects.contains(.cancelReconnect))
        #expect(sentActions(effects) == [.stop])
        #expect(effects.contains(.notifyMixer))
        #expect(state.snapshot == .idle)
        #expect(state.playbackID == nil)
        #expect(state.request == nil)
    }

    @Test func stopResetsReconnectPolicy() {
        var state = playingState()
        _ = state.reduce(event(.failed, id(0)), now: at(1))
        _ = state.reduce(.stop, now: at(2))
        _ = state.reduce(.play(Self.radio), now: at(3))

        let effects = state.reduce(event(.failed, id(1)), now: at(4))
        #expect(scheduledReconnects(effects) == [.seconds(1)])
    }

    // MARK: - Track info and analysis availability

    @Test func trackInfoUpdatesSnapshotAndClearsOnNewPlay() throws {
        var state = playingState()
        _ = state.reduce(.helperEvent(.init(playbackID: id(0), trackInfo: "Artist - Song")), now: at(1))
        try #require(state.snapshot.trackInfo == "Artist - Song")

        _ = state.reduce(.play(Self.otherRadio), now: at(2))
        #expect(state.snapshot.trackInfo == "")
        #expect(state.snapshot.title == "Other FM")
    }

    @Test func analysisAvailabilityTracksHelper() {
        var state = playingState()
        _ = state.reduce(.helperEvent(.init(playbackID: id(0), analysisAvailable: true)), now: at(1))
        #expect(state.snapshot.analysisAvailable)

        _ = state.reduce(.helperEvent(.init(playbackID: id(0), analysisAvailable: false)), now: at(2))
        #expect(state.snapshot.analysisAvailable == false)

        _ = state.reduce(.helperEvent(.init(playbackID: id(0), analysisAvailable: true)), now: at(3))
        _ = state.reduce(.play(Self.otherRadio), now: at(4))
        #expect(state.snapshot.analysisAvailable == false)
    }

    // MARK: - v1 helpers

    @Test func v1HelperEventsMapToPhases() {
        var state = makeState()
        _ = state.reduce(.play(Self.radio), now: at(0))
        _ = state.reduce(.helperEvent(.init(playbackID: id(0), isReady: true)), now: at(0))
        _ = state.reduce(.helperEvent(.init(playbackID: id(0), isBuffering: true)), now: at(0))
        #expect(state.snapshot.phase == .buffering)

        _ = state.reduce(.helperEvent(.init(playbackID: id(0), isBuffering: false)), now: at(1))
        #expect(state.snapshot.phase == .playing)

        let failed = state.reduce(.helperEvent(.init(playbackID: id(0), hasFailed: true)), now: at(2))
        #expect(state.snapshot.phase == .reconnecting(attempt: 1))
        #expect(scheduledReconnects(failed) == [.seconds(1)])
    }

    @Test func eventSummaryProjectsHelperEvent() {
        let event = PlaybackHelperEvent(isReady: true, phase: .playing, trackInfo: "Song", analysisAvailable: true,
                                        playbackID: id(7), isBuffering: false, hasFailed: false)
        let summary = PlaybackHelperEventSummary(event)
        #expect(summary == PlaybackHelperEventSummary(playbackID: id(7), isReady: true, phase: .playing,
                                                      trackInfo: "Song", analysisAvailable: true,
                                                      isBuffering: false, hasFailed: false))
    }
}
