@preconcurrency import AVFoundation
import CoreAudio
import Extensions
import os
import ScreenGuide

/// Keeps one microphone and one loudspeaker open together for a continuous conversation, so that the user can talk over
/// Skywalk. Audio lives in memory for moments only. Where it cannot run, everything goes on as without it.
actor ScreenGuideDuplexHub {
    static let shared = ScreenGuideDuplexHub()
    /// What is said while a sentence is being finished belongs to the next one.
    private static let keptTime: Duration = .seconds(3)

    /// Whether it runs and is trusted, readable without waiting for it: opening a device can take long.
    struct Status: Sendable { var isRunning = false, isClean = false }
    nonisolated let status = OSAllocatedUnfairLock(initialState: Status())

    enum Playback: Sendable {
        case played
        /// Something else is played, or nobody wants to hear it any more.
        case replaced
        /// The devices changed or the microphone was closed. It was not heard to the end.
        case interrupted
    }

    private struct Listener {
        var id: UUID
        var format: AVAudioFormat
        var onBuffer: @Sendable (AVAudioPCMBuffer) -> Void
        var onFailure: @Sendable (ScreenGuideVoiceFailure) -> Void
    }

    private var session: (id: UUID, status: AsyncStream<Bool>.Continuation)?
    private var unit: ScreenGuideDuplexUnit? { didSet { publish() } }
    private var meter = ScreenGuideEchoMeter()
    /// The devices that have shown that they hear no echo, and how loud it was then, until the app is quit.
    private var cleanRoutes: [String: Float] = [:]
    /// They heard it in spite of that. Not tried again in this session.
    private var distrusted: Set<String> = []
    private var route = ""
    private var isClean = false { didSet { publish() } }
    private var volume: Float = 1
    private var canMeasure = false
    private var ticks = 0
    /// Since when somebody has been heard over Skywalk.
    private var talkingSince: ContinuousClock.Instant?
    private var quietTicks = 0
    private var ticking: Task<Void, Never>?
    private var watching: ScreenGuideDeviceWatch?
    private var listener: Listener?
    private var converter: AVAudioConverter?
    private var kept: [Float] = []
    private var keepsUntil: ContinuousClock.Instant?
    /// Not while listening is paused.
    private var mayKeep = false
    private var playing: UUID?

    /// Runs as long as somebody reads this. Tells at once, and whenever it changes, whether one can talk over Skywalk.
    nonisolated func run() -> AsyncStream<Bool> {
        let (stream, status) = AsyncStream.makeStream(of: Bool.self)
        let id = UUID()
        let start = Task {
            // What is spoken without it would be heard.
            await ScreenGuideSpeaker.shared.stopOutsideDuplex()
            await self.begin(id, status)
        }
        status.onTermination = { _ in
            Task {
                // Never before it has begun.
                await start.value
                await self.end(id)
            }
        }
        return stream
    }

    private func begin(_ id: UUID, _ status: AsyncStream<Bool>.Continuation) {
        session?.status.finish()
        close()
        session = (id, status)
        distrusted = []
        watching = ScreenGuideDeviceWatch { [weak self] in Task { await self?.devicesChanged(id) } }
        open()
        status.yield(isClean)
    }

    private func end(_ id: UUID) {
        guard session?.id == id else { return }
        session = nil
        watching = nil
        close()
    }

    private func devicesChanged(_ id: UUID) {
        guard session?.id == id, ScreenGuideDeviceWatch.route() != route else { return }
        close()
        open()
        session?.status.yield(isClean)
    }

    private func open() {
        route = ScreenGuideDeviceWatch.route()
        guard !ScreenGuideMicrophone.isDefaultInputMuted() else { return }
        do {
            let unit = try ScreenGuideDuplexUnit()
            try unit.start()
            self.unit = unit
        } catch {
            Logger.screenGuide.notice("Duplex: not available")
            return
        }
        meter = ScreenGuideEchoMeter()
        checkVolume()
        isClean = isKnownClean
        Logger.screenGuide.notice("Duplex: open, clean \(self.isClean, privacy: .public)")
        ticking = Task { [weak self] in
            while (try? await Task.sleep(for: ScreenGuideEchoMeter.slice)) != nil { await self?.tick() }
        }
    }

    private func close() {
        ticking?.cancel()
        ticking = nil
        unit?.stop()
        unit = nil
        isClean = false
        playing = nil
        forget()
        converter = nil
        // The next recording takes the microphone that is there then.
        let listener = listener
        self.listener = nil
        listener?.onFailure(.deviceChanged)
    }

    private func publish() {
        let new = Status(isRunning: unit != nil, isClean: isClean)
        status.withLock { $0 = new }
    }

    /// Louder than when it was measured is another matter.
    private var isKnownClean: Bool { cleanRoutes[route].map { volume <= $0 + 0.1 } ?? false }

    /// Without sound or without a microphone there is nothing to measure.
    private func checkVolume() {
        volume = ScreenGuideDeviceWatch.outputVolume()
        canMeasure = volume > 0 && !ScreenGuideMicrophone.isDefaultInputMuted() && !distrusted.contains(route)
        if isClean, !isKnownClean {
            meter = ScreenGuideEchoMeter()
            update(false)
        }
    }

    // MARK: Hearing

    /// Nil where it does not run. The buffers begin with what was said since the last recording was finished.
    func microphone(
        _ format: AVAudioFormat, onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
        onFailure: @escaping @Sendable (ScreenGuideVoiceFailure) -> Void
    ) throws -> ScreenGuideDuplexMicrophone? {
        guard unit != nil else { return nil }
        guard !ScreenGuideMicrophone.isDefaultInputMuted() else { throw ScreenGuideVoiceFailure.microphoneMuted }
        let id = UUID()
        converter = nil
        listener = Listener(id: id, format: format, onBuffer: onBuffer, onFailure: onFailure)
        let kept = isKeeping ? kept : []
        forget()
        mayKeep = true
        if !kept.isEmpty {
            Logger.screenGuide.notice("Duplex: kept \(kept.count * 1000 / Int(ScreenGuideDuplexUnit.sampleRate), privacy: .public) ms")
        }
        deliver(kept)
        return ScreenGuideDuplexMicrophone(hub: self, id: id)
    }

    fileprivate func finish(_ id: UUID, keeping: Bool) {
        guard listener?.id == id else { return }
        if keeping { tick() }
        listener = nil
        if keeping, mayKeep { keepsUntil = .now + Self.keptTime }
    }

    /// Nothing that was said while listening is paused may turn up later.
    func forget() {
        kept = []
        keepsUntil = nil
        mayKeep = false
    }

    private var isKeeping: Bool { keepsUntil.map { $0 > .now } ?? false }

    private func tick() {
        guard let unit else { return }
        var samples = [Float](repeating: 0, count: unit.heard.count)
        if !samples.isEmpty { samples.withUnsafeMutableBufferPointer { _ = unit.heard.read($0.baseAddress!, count: $0.count) } }
        ticks += 1
        if ticks % 25 == 0 { checkVolume() }
        let played = unit.played.takeLevel(), heard = unit.heard.takeLevel()
        followTalking(heard)
        let wasClean = meter.isClean
        meter.add(played: played, heard: samples.isEmpty || !canMeasure ? nil : heard)
        if meter.isClean, !isClean { update(true) } else if wasClean, !meter.isClean { distrust() }
        if listener != nil {
            deliver(samples)
        } else if isKeeping {
            kept += samples
        } else {
            kept = []
        }
    }

    /// Only for the log: how long Skywalk goes on when the user talks over it.
    private func followTalking(_ level: Float) {
        guard playing != nil, isClean, meter.isLoud(level) else {
            quietTicks += 1
            if quietTicks > 15 { talkingSince = nil }
            return
        }
        quietTicks = 0
        talkingSince = talkingSince ?? .now
    }

    private func deliver(_ samples: [Float]) {
        guard let listener, !samples.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: ScreenGuideDuplexUnit.sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: $0.count) }
        guard let result = ScreenGuideMicrophone.convert(buffer, to: listener.format, using: &converter) else {
            return listener.onFailure(.recordingFailed)
        }
        if result.frameLength > 0 { listener.onBuffer(result) }
    }

    /// Skywalk's own voice was heard.
    func distrust() {
        meter = ScreenGuideEchoMeter()
        distrusted.insert(route)
        canMeasure = false
        guard isClean else { return }
        update(false)
    }

    private func update(_ isClean: Bool) {
        self.isClean = isClean
        cleanRoutes[route] = isClean ? volume : nil
        Logger.screenGuide.notice("Duplex: clean \(isClean, privacy: .public)")
        session?.status.yield(isClean)
    }

    // MARK: Speaking

    /// Returns when all of it has been played, or at once when the task is cancelled.
    func play(_ chunks: AsyncStream<[Float]>) async -> Playback {
        guard let unit else { return .interrupted }
        let id = UUID()
        playing = id
        unit.played.clear()
        for await chunk in chunks {
            var rest = chunk[...]
            while !rest.isEmpty {
                if let end = end(of: id, unit) { return end }
                let count = rest.withUnsafeBufferPointer { unit.played.write($0.baseAddress!, count: $0.count) }
                rest = rest.dropFirst(count)
                if !rest.isEmpty, await isStuck(unit) { return stuck(unit) }
            }
        }
        while unit.played.count > 0 {
            if let end = end(of: id, unit) { return end }
            if await isStuck(unit) { return stuck(unit) }
        }
        if let end = end(of: id, unit) { return end }
        playing = nil
        return .played
    }

    /// Silences it if it was cancelled. Nil while it may go on.
    private func end(of id: UUID, _ unit: ScreenGuideDuplexUnit) -> Playback? {
        guard self.unit === unit else { return Task.isCancelled ? .replaced : .interrupted }
        guard playing == id else { return .replaced }
        guard Task.isCancelled else { return nil }
        if let talkingSince {
            Logger.screenGuide.notice("Duplex: silent after \((ContinuousClock.now - talkingSince).wholeMilliseconds, privacy: .public) ms")
        }
        talkingSince = nil
        playing = nil
        unit.played.clear()
        return .replaced
    }

    /// Waits until some of it was played. True if nothing is played any more, which a broken connection can cause.
    private func isStuck(_ unit: ScreenGuideDuplexUnit) async -> Bool {
        let count = unit.played.count
        for _ in 0..<100 {
            guard (try? await Task.sleep(for: .milliseconds(10))) != nil, self.unit === unit else { return false }
            if unit.played.count != count || count == 0 { return false }
        }
        return true
    }

    private func stuck(_ unit: ScreenGuideDuplexUnit) -> Playback {
        guard self.unit === unit else { return .interrupted }
        Logger.screenGuide.warning("Duplex: playback stopped")
        close()
        session?.status.yield(false)
        return .interrupted
    }
}

struct ScreenGuideDuplexMicrophone: ScreenGuideAudioSource {
    fileprivate let hub: ScreenGuideDuplexHub
    fileprivate let id: UUID

    /// It is open already.
    func start() {}
    func stop() async { await hub.finish(id, keeping: true) }
    func discard() async { await hub.finish(id, keeping: false) }
}
