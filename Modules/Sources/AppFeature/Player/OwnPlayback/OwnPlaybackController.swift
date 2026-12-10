import AppKit
import AudioVisualizer
import Extensions
import Foundation
import OSLog

/// Owns the helper transport and the pure `OwnPlaybackState`; executes its effects, fans out
/// snapshots and spectrum frames, and counts spectrum subscribers as analysis demand.
/// Posts `.ownPlaybackStateChanged` with `object: self`.
@MainActor
final class OwnPlaybackController {
    static let maximumURLLength = 8_192
    static let allowedSchemes: Set<String> = ["http", "https", "file"]
    private static let mixerRepostDelay: Duration = .seconds(1)

    /// The app's live controller. Remote commands follow the Radio preference, as before.
    static let shared: OwnPlaybackController = {
        let controller = OwnPlaybackController(transport: PlaybackHelperProcess(),
                                               volume: { Preferences.shared.volume },
                                               nowPlaying: OwnPlaybackNowPlaying())
        if Preferences.shared.radioEnable { controller.setRemoteCommandsEnabled(true) }
        return controller
    }()

    let transport: PlaybackHelperTransport
    private let currentVolume: () -> Float
    private let clock: any Clock<Duration>
    private let now: @Sendable () -> ContinuousClock.Instant
    private let nowPlaying: OwnPlaybackNowPlaying?
    private var state: OwnPlaybackState
    private var snapshotStreams: [UUID: AsyncStream<OwnPlaybackSnapshot>.Continuation] = [:]
    private var spectrumStreams: [UUID: AsyncStream<SpectrumFrame>.Continuation] = [:]
    private var reconnectTask: Task<Void, Never>?
    private var repostTask: Task<Void, Never>?
    private var stableTask: Task<Void, Never>?
    private var pendingInputs: [OwnPlaybackInput] = []
    private var isDispatching = false
    /// Removed in `deinit`; only ever mutated on the main actor during init.
    nonisolated(unsafe) var systemObservers: [NSObjectProtocol] = []

    /// The most recent owner, kept after playback stops so a remote Play resumes it.
    private(set) var lastOwner: OwnPlaybackOwner?
    var onOwnerReplaced: ((OwnPlaybackOwner) -> Void)?
    var onRemoteCommand: ((OwnPlaybackOwner?, OwnPlaybackRemoteCommand) -> Void)?

    init(transport: PlaybackHelperTransport, volume: @escaping () -> Float,
         clock: any Clock<Duration> = ContinuousClock(),
         now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
         makeID: @escaping @Sendable () -> UUID = UUID.init,
         nowPlaying: OwnPlaybackNowPlaying? = nil) {
        self.transport = transport
        self.currentVolume = volume
        self.clock = clock
        self.now = now
        self.nowPlaying = nowPlaying
        self.state = OwnPlaybackState(makeID: makeID)
        registerSystemObservers()
    }

    deinit {
        for observer in systemObservers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    var snapshot: OwnPlaybackSnapshot { state.snapshot }
    var helperIdentity: OwnPlaybackSource.HelperIdentity? { transport.identity }
    var spectrumDemand: Int { spectrumStreams.count }

    // MARK: - Commands

    func play(_ request: OwnPlaybackRequest) {
        guard Self.isPlayable(request.url) else {
            Logger.player.error("Rejected playback request with an unsupported URL")
            return
        }
        dispatch(.play(request))
    }

    func stop() {
        dispatch(.stop)
    }

    func setVolume(_ value: Float) {
        transport.send(.init(action: .volume, volume: value))
    }

    func setRemoteCommandsEnabled(_ enabled: Bool) {
        nowPlaying?.setRemoteCommandsEnabled(enabled) { [weak self] command in
            guard let self else { return }
            onRemoteCommand?(snapshot.owner ?? lastOwner, command)
        }
        if enabled { nowPlaying?.apply(snapshot) }
    }

    private static func isPlayable(_ url: URL) -> Bool {
        url.absoluteString.utf8.count <= maximumURLLength
            && allowedSchemes.contains(url.scheme?.lowercased() ?? "")
    }

    // MARK: - Streams

    /// Yields the current snapshot first; `bufferingNewest(1)`.
    func snapshots() -> AsyncStream<OwnPlaybackSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(of: OwnPlaybackSnapshot.self,
                                                            bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        snapshotStreams[id] = continuation
        continuation.yield(snapshot)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in self?.snapshotStreams[id] = nil }
        }
        return stream
    }

    /// Each live subscription counts as analysis demand; `bufferingNewest(1)`.
    func spectrum() -> AsyncStream<SpectrumFrame> {
        let (stream, continuation) = AsyncStream.makeStream(of: SpectrumFrame.self,
                                                            bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        spectrumStreams[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in self?.removeSpectrumSubscriber(id) }
        }
        if spectrumStreams.count == 1 { sendAnalysisDemand() }
        return stream
    }

    private func removeSpectrumSubscriber(_ id: UUID) {
        guard spectrumStreams.removeValue(forKey: id) != nil else { return }
        if spectrumStreams.isEmpty { sendAnalysisDemand() }
    }

    private func sendAnalysisDemand() {
        transport.send(.init(action: .visible, isVisible: spectrumDemand > 0))
    }

    func deliver(_ frame: SpectrumFrame) {
        for continuation in spectrumStreams.values { continuation.yield(frame) }
    }

    // MARK: - State machine

    func dispatch(_ input: OwnPlaybackInput) {
        // Effects invoke owner callbacks and synchronous notification observers. Complete each
        // transition before processing their commands so an older play cannot follow a newer stop.
        pendingInputs.append(input)
        guard !isDispatching else { return }
        isDispatching = true
        defer { isDispatching = false }
        while !pendingInputs.isEmpty {
            let next = pendingInputs.removeFirst()
            let before = state.snapshot
            let effects = state.reduce(next, now: now())
            execute(effects)
            publish(from: before)
        }
    }

    /// Whether `playbackID` belongs to the current playback; spectrum frames bypass the reducer.
    func isCurrent(_ playbackID: UUID?) -> Bool {
        playbackID == nil || playbackID == state.playbackID
    }

    private func publish(from before: OwnPlaybackSnapshot) {
        let after = state.snapshot
        guard after != before else { return }
        if let owner = after.owner { lastOwner = owner }
        for continuation in snapshotStreams.values { continuation.yield(after) }
        nowPlaying?.apply(after)
        updateStableTimer(from: before.phase, to: after.phase)
    }

    private func updateStableTimer(from old: OwnPlaybackPhase, to new: OwnPlaybackPhase) {
        if new != .playing {
            stableTask?.cancel()
            stableTask = nil
        } else if old != .playing {
            stableTask?.cancel()
            stableTask = Task { [weak self, clock] in
                try? await clock.sleep(for: StreamReconnectPolicy.stableAfter)
                guard !Task.isCancelled, let self else { return }
                dispatch(.stableTick(now: now()))
            }
        }
    }

    private func execute(_ effects: [OwnPlaybackEffect]) {
        for effect in effects {
            switch effect {
            case .startHelperIfNeeded:
                guard startHelper() else {
                    abortFailedStart()
                    return
                }
            case let .send(action, url, isNoise, playbackID):
                send(action, url: url, isNoise: isNoise, playbackID: playbackID)
            case let .scheduleReconnect(delay, playbackID):
                reconnectTask?.cancel()
                reconnectTask = Task { [weak self, clock] in
                    try? await clock.sleep(for: delay)
                    guard !Task.isCancelled, let self else { return }
                    dispatch(.reconnectTimerFired(playbackID: playbackID))
                }
            case .cancelReconnect:
                reconnectTask?.cancel()
                reconnectTask = nil
            case let .ownerReplaced(owner):
                onOwnerReplaced?(owner)
            case .notifyMixer:
                postMixerNotification()
            case .notifyMixerAfterAudioStarts:
                repostTask?.cancel()
                repostTask = Task { [weak self, clock] in
                    try? await clock.sleep(for: Self.mixerRepostDelay)
                    guard !Task.isCancelled, let self, snapshot.isActive else { return }
                    postMixerNotification()
                }
            }
        }
    }

    private func send(_ action: PlaybackHelperCommand.Action, url: URL?, isNoise: Bool, playbackID: UUID?) {
        guard action == .play, let url else {
            transport.send(.init(action: action, playbackID: playbackID))
            return
        }
        // Every play is followed by the current analysis demand and volume: the helper starts with neither.
        transport.send(.init(action: .play, url: url.absoluteString, isNoise: isNoise, playbackID: playbackID))
        transport.send(.init(action: .visible, isVisible: spectrumDemand > 0))
        transport.send(.init(action: .volume, volume: currentVolume()))
    }

    /// The helper could not be launched: end playback quietly instead of retrying a broken launch.
    private func abortFailedStart() {
        Logger.player.error("Playback helper could not be started")
        for effect in state.reduce(.stop, now: now()) {
            switch effect {
            case .send: continue
            default: execute([effect])
            }
        }
    }

    private func postMixerNotification() {
        NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: self)
    }
}
