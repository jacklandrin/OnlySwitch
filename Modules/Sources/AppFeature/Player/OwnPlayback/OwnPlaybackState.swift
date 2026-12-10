import Foundation

enum OwnPlaybackOwner: Equatable, Sendable {
    case radio(stationID: UUID)
    case noise(trackID: String)
}

struct OwnPlaybackRequest: Equatable, Sendable {
    var owner: OwnPlaybackOwner
    var url: URL
    var title: String
}

enum OwnPlaybackPhase: Equatable, Sendable {
    case idle, connecting, buffering, playing, reconnecting(attempt: Int), failed
}

struct OwnPlaybackSnapshot: Equatable, Sendable {
    var owner: OwnPlaybackOwner?
    var title: String
    var phase: OwnPlaybackPhase
    var trackInfo: String
    var analysisAvailable: Bool
    /// Desired playing (includes buffering/reconnecting).
    var isActive: Bool { phase != .idle && phase != .failed }
    static let idle = Self(owner: nil, title: "", phase: .idle, trackInfo: "", analysisAvailable: false)
}

/// Equatable projection of `PlaybackHelperEvent` (the spectrum is excluded; it bypasses the state machine).
struct PlaybackHelperEventSummary: Equatable, Sendable {
    var playbackID: UUID?
    var isReady: Bool?
    var phase: PlaybackHelperEvent.Phase?
    var trackInfo: String?
    var analysisAvailable: Bool?
    var isBuffering: Bool?
    var hasFailed: Bool?

    init(playbackID: UUID? = nil, isReady: Bool? = nil, phase: PlaybackHelperEvent.Phase? = nil,
         trackInfo: String? = nil, analysisAvailable: Bool? = nil, isBuffering: Bool? = nil, hasFailed: Bool? = nil) {
        self.playbackID = playbackID
        self.isReady = isReady
        self.phase = phase
        self.trackInfo = trackInfo
        self.analysisAvailable = analysisAvailable
        self.isBuffering = isBuffering
        self.hasFailed = hasFailed
    }

    /// False for spectrum-only events, which never change the state machine.
    var carriesState: Bool {
        phase != nil || trackInfo != nil || analysisAvailable != nil || isBuffering != nil || hasFailed != nil
    }

    init(_ event: PlaybackHelperEvent) {
        self.init(playbackID: event.playbackID, isReady: event.isReady, phase: event.phase,
                  trackInfo: event.trackInfo, analysisAvailable: event.analysisAvailable,
                  isBuffering: event.isBuffering, hasFailed: event.hasFailed)
    }
}

enum OwnPlaybackInput: Equatable, Sendable {
    case play(OwnPlaybackRequest), pause, stop
    case helperEvent(PlaybackHelperEventSummary)
    case helperTerminated
    case reconnectTimerFired(playbackID: UUID)
    case systemDidWake
    case stableTick(now: ContinuousClock.Instant)
}

enum OwnPlaybackEffect: Equatable, Sendable {
    case startHelperIfNeeded
    case send(PlaybackHelperCommand.Action, url: URL?, isNoise: Bool, playbackID: UUID?)
    case scheduleReconnect(after: Duration, playbackID: UUID)
    case cancelReconnect
    /// Tells the previous owner's controller it stopped.
    case ownerReplaced(OwnPlaybackOwner)
    /// Posts `.ownPlaybackStateChanged`.
    case notifyMixer
    /// One delayed re-post, 1 s after audio starts.
    case notifyMixerAfterAudioStarts
}

/// Pure playback state machine: owner exclusivity, phases, stale-event filtering and the reconnect and
/// helper-restart decisions. It performs no I/O; the controller executes the returned effects.
struct OwnPlaybackState: Equatable, Sendable {
    /// A radio that is still "wanted" and was woken from sleep reconnects after this delay.
    static let wakeReconnectDelay: Duration = .seconds(2)

    private(set) var snapshot: OwnPlaybackSnapshot = .idle
    private(set) var request: OwnPlaybackRequest?
    private(set) var playbackID: UUID?
    private var playingSince: ContinuousClock.Instant?
    /// True while a scheduled reconnect timer is outstanding; duplicate failure events are ignored then.
    private var reconnectPending = false
    var policy = StreamReconnectPolicy()
    /// Injected for tests; excluded from `==`.
    var makeID: @Sendable () -> UUID

    init(makeID: @escaping @Sendable () -> UUID = UUID.init) {
        self.makeID = makeID
    }

    mutating func reduce(_ input: OwnPlaybackInput, now: ContinuousClock.Instant) -> [OwnPlaybackEffect] {
        switch input {
        case let .play(request): start(request)
        case .pause: end(action: .pause)
        case .stop: end(action: .stop)
        case let .helperEvent(summary): apply(summary, now: now)
        case .helperTerminated: restartHelper(now: now)
        case let .reconnectTimerFired(id): reconnect(timerID: id)
        case .systemDidWake: scheduleWakeReconnect()
        case let .stableTick(tickNow): markStable(now: tickNow)
        }
    }

    // MARK: - Commands

    private mutating func start(_ newRequest: OwnPlaybackRequest) -> [OwnPlaybackEffect] {
        var effects: [OwnPlaybackEffect] = []
        if let previous = snapshot.owner, previous != newRequest.owner {
            effects.append(.ownerReplaced(previous))
        }
        if case .reconnecting = snapshot.phase { effects.append(.cancelReconnect) }
        policy.reset()
        reconnectPending = false
        request = newRequest
        snapshot = OwnPlaybackSnapshot(owner: newRequest.owner, title: newRequest.title, phase: .connecting,
                                       trackInfo: "", analysisAvailable: false)
        playingSince = nil
        effects.append(.startHelperIfNeeded)
        effects.append(sendPlay(newRequest))
        effects.append(.notifyMixer)
        return effects
    }

    private mutating func end(action: PlaybackHelperCommand.Action) -> [OwnPlaybackEffect] {
        guard snapshot != .idle || request != nil else { return [] }
        policy.reset()
        reconnectPending = false
        request = nil
        playbackID = nil
        playingSince = nil
        snapshot = .idle
        return [.cancelReconnect, .send(action, url: nil, isNoise: false, playbackID: nil), .notifyMixer]
    }

    /// Starts a new helper playback for `request` with a fresh ID (new play, reconnect or helper restart).
    private mutating func sendPlay(_ request: OwnPlaybackRequest) -> OwnPlaybackEffect {
        let id = makeID()
        playbackID = id
        snapshot.analysisAvailable = false
        return .send(.play, url: request.url, isNoise: isNoise(request), playbackID: id)
    }

    private func isNoise(_ request: OwnPlaybackRequest) -> Bool {
        if case .noise = request.owner { true } else { false }
    }

    private var reconnectsOnFailure: Bool {
        guard let request else { return false }
        return !isNoise(request)
    }

    // MARK: - Helper events

    private mutating func apply(_ event: PlaybackHelperEventSummary, now: ContinuousClock.Instant) -> [OwnPlaybackEffect] {
        guard request != nil, snapshot.phase != .failed,
              event.playbackID == nil || event.playbackID == playbackID else { return [] }
        if let info = event.trackInfo { snapshot.trackInfo = info }
        if let available = event.analysisAvailable { snapshot.analysisAvailable = available }
        if let phase = event.phase { return apply(phase, now: now) }
        if event.hasFailed == true { return apply(.failed, now: now) }
        if let buffering = event.isBuffering { return apply(buffering ? .buffering : .playing, now: now) }
        return []
    }

    private mutating func apply(_ phase: PlaybackHelperEvent.Phase, now: ContinuousClock.Instant) -> [OwnPlaybackEffect] {
        switch phase {
        case .connecting:
            if case .reconnecting = snapshot.phase { return [] }
            snapshot.phase = .connecting
            return []
        case .buffering:
            if case .reconnecting = snapshot.phase { return [] }
            snapshot.phase = .buffering
            return []
        case .playing:
            return becamePlaying(now: now)
        case .stalled:
            return reconnectsOnFailure ? beginReconnect() : bufferNoise()
        case .ended:
            return reconnectsOnFailure ? beginReconnect() : []
        case .failed:
            return reconnectsOnFailure ? beginReconnect() : failNoise()
        }
    }

    private mutating func becamePlaying(now: ContinuousClock.Instant) -> [OwnPlaybackEffect] {
        guard snapshot.phase != .playing else { return [] }
        var effects: [OwnPlaybackEffect] = []
        if case .reconnecting = snapshot.phase { effects.append(.cancelReconnect) }
        snapshot.phase = .playing
        reconnectPending = false
        playingSince = now
        effects.append(.notifyMixer)
        effects.append(.notifyMixerAfterAudioStarts)
        return effects
    }

    private mutating func bufferNoise() -> [OwnPlaybackEffect] {
        snapshot.phase = .buffering
        return []
    }

    private mutating func failNoise() -> [OwnPlaybackEffect] {
        finishFailed()
        return [.cancelReconnect, .notifyMixer]
    }

    private mutating func finishFailed() {
        snapshot.phase = .failed
        reconnectPending = false
        request = nil
        playbackID = nil
        playingSince = nil
    }

    // MARK: - Reconnect

    private mutating func beginReconnect() -> [OwnPlaybackEffect] {
        guard let id = playbackID, !reconnectPending else { return [] }
        guard let delay = policy.nextDelay() else {
            finishFailed()
            return [.cancelReconnect, .send(.stop, url: nil, isNoise: false, playbackID: nil), .notifyMixer]
        }
        snapshot.phase = .reconnecting(attempt: policy.attempt)
        reconnectPending = true
        playingSince = nil
        return [.scheduleReconnect(after: delay, playbackID: id)]
    }

    private mutating func reconnect(timerID: UUID) -> [OwnPlaybackEffect] {
        guard let request, timerID == playbackID, case .reconnecting = snapshot.phase else { return [] }
        reconnectPending = false
        return [.startHelperIfNeeded, sendPlay(request)]
    }

    private mutating func scheduleWakeReconnect() -> [OwnPlaybackEffect] {
        guard reconnectsOnFailure, snapshot.isActive, let id = playbackID else { return [] }
        snapshot.phase = .reconnecting(attempt: max(1, policy.attempt))
        reconnectPending = true
        playingSince = nil
        return [.scheduleReconnect(after: Self.wakeReconnectDelay, playbackID: id)]
    }

    private mutating func markStable(now: ContinuousClock.Instant) -> [OwnPlaybackEffect] {
        guard snapshot.phase == .playing, let playingSince else { return [] }
        policy.markStablePlayback(since: playingSince, now: now)
        return []
    }

    // MARK: - Helper crashes

    private mutating func restartHelper(now: ContinuousClock.Instant) -> [OwnPlaybackEffect] {
        guard let request, snapshot.isActive else { return [.notifyMixer] }
        var effects: [OwnPlaybackEffect] = []
        if case .reconnecting = snapshot.phase { effects.append(.cancelReconnect) }
        guard policy.allowHelperRestart(now: now) else {
            finishFailed()
            effects.append(.notifyMixer)
            return effects
        }
        snapshot.phase = .connecting
        reconnectPending = false
        playingSince = nil
        effects.append(.startHelperIfNeeded)
        effects.append(sendPlay(request))
        effects.append(.notifyMixer)
        return effects
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.snapshot == rhs.snapshot && lhs.request == rhs.request
            && lhs.playbackID == rhs.playbackID && lhs.policy == rhs.policy
            && lhs.playingSince == rhs.playingSince && lhs.reconnectPending == rhs.reconnectPending
    }
}
