import AudioVisualizer
import AVFoundation
import Extensions
import Foundation
import os

extension PlaybackHelperEngine {
    func startStream(url: URL) {
        let generation = streamGeneration
        emit(.init(phase: .connecting, isBuffering: true))
        streamTask = Task { [weak self] in
            await self?.runStream(url: url, generation: generation)
        }
    }

    private func runStream(url: URL, generation: Int) async {
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        item.allowedAudioSpatializationFormats = .monoStereoAndMultichannel
        let metadata = AVPlayerItemMetadataOutput(identifiers: nil)
        metadata.setDelegate(self, queue: .main)
        item.add(metadata)

        var supportsMixedOutput = false
        if #available(macOS 27, *) { supportsMixedOutput = true }
        var audioTrack: AVAssetTrack?
        var trackLoadTimedOut = false
        if !supportsMixedOutput {
            let loaded = await Self.loadFirstAudioTrack(of: asset, timeout: .seconds(3))
            audioTrack = loaded.track?.value
            trackLoadTimedOut = loaded.timedOut
        }
        guard !Task.isCancelled, generation == streamGeneration, desiredPlaybackActive else { return }

        let plan = SpectrumTapPlan.decide(audioTrackCount: audioTrack == nil ? 0 : 1,
                                         timedOut: trackLoadTimedOut, supportsMixedOutput: supportsMixedOutput)
        var analysisAvailable = false
        if plan != .unavailable {
            let tap = PlaybackSpectrumTap { [weak self] frame in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.emitSpectrum(frame, generation: generation) }
                }
            }
            let mix = plan == .mixedOutput ? tap.makeMixedAudioMix() : audioTrack.flatMap { tap.makeAudioMix(for: $0) }
            if let mix {
                item.audioMix = mix
                spectrumTap = tap
                tap.setEnabled(analysisDemand)
                analysisAvailable = true
            } else {
                tap.invalidate()
            }
        }
        emit(.init(analysisAvailable: analysisAvailable))

        observe(item, generation: generation)
        player.volume = volume
        player.replaceCurrentItem(with: item)
        player.play()
    }

    private func emitSpectrum(_ frame: SpectrumFrame, generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive else { return }
        emit(.init(spectrum: frame))
    }

    // MARK: - Observation

    private func observe(_ item: AVPlayerItem, generation: Int) {
        streamObservations.append(item.observe(\.status, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.itemStatusChanged(generation: generation) }
            }
        })
        streamObservations.append(player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.timeControlChanged(generation: generation) }
            }
        })
        let center = NotificationCenter.default
        let events: [(Notification.Name, PlaybackHelperEvent.Phase)] = [
            (AVPlayerItem.playbackStalledNotification, .stalled),
            (AVPlayerItem.didPlayToEndTimeNotification, .ended),
            (AVPlayerItem.failedToPlayToEndTimeNotification, .failed)
        ]
        for (name, phase) in events {
            streamNotifications.append(center.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report(phase, generation: generation) }
            })
        }
    }

    private func itemStatusChanged(generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive,
              let item = player.currentItem, item.status == .failed else { return }
        if let error = item.error {
            Logger.player.error("helper stream failed: \(error.localizedDescription)")
        }
        report(.failed, generation: generation)
    }

    private func timeControlChanged(generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive else { return }
        switch player.timeControlStatus {
        case .waitingToPlayAtSpecifiedRate: report(.buffering, generation: generation)
        case .playing: report(.playing, generation: generation)
        default: break
        }
    }

    /// Emits the v2 phase together with the v1 fields so an older host still follows along.
    private func report(_ phase: PlaybackHelperEvent.Phase, generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive else { return }
        var event = PlaybackHelperEvent(phase: phase)
        switch phase {
        case .connecting, .buffering, .stalled: event.isBuffering = true
        case .playing, .ended: event.isBuffering = false
        case .failed:
            event.isBuffering = false
            event.hasFailed = true
        }
        if phase == .failed, let error = player.currentItem?.error as NSError? {
            event.failureReason = "\(error.domain) \(error.code)"
        }
        emit(event)
    }

    func teardownStream() {
        streamObservations.removeAll()
        for token in streamNotifications { NotificationCenter.default.removeObserver(token) }
        streamNotifications.removeAll()
        spectrumTap?.invalidate()
        spectrumTap = nil
        lastTrackInfo = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - Metadata

    func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        guard player.currentItem?.outputs.contains(where: { $0 === output }) == true else { return }
        let entries = groups.map { group in
            group.items.map { item in
                StreamMetadataNormalizer.Entry(identifier: item.identifier?.rawValue ?? "", value: item.value(forKeyPath: "value") as? String)
            }
        }
        guard let title = StreamMetadataNormalizer.title(from: entries), title != lastTrackInfo else { return }
        lastTrackInfo = title
        emit(.init(trackInfo: title))
    }

    // MARK: - Track loading

    /// `AVAssetTrack` crosses isolation once, immediately consumed by the engine on the main actor.
    struct LoadedTrack: @unchecked Sendable { let value: AVAssetTrack }

    /// Races `loadTracks` against `timeout`. A task group is deliberately not used: `loadTracks` is not
    /// cancellation-aware, and a group would wait for it on scope exit, defeating the timeout.
    nonisolated static func loadFirstAudioTrack(of asset: AVURLAsset, timeout: Duration)
        async -> (track: LoadedTrack?, timedOut: Bool) {
        await withCheckedContinuation { continuation in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<(track: LoadedTrack?, timedOut: Bool), Never>?>(
                initialState: continuation)
            let finish: @Sendable ((track: LoadedTrack?, timedOut: Bool)) -> Void = { result in
                pending.withLock { state -> CheckedContinuation<(track: LoadedTrack?, timedOut: Bool), Never>? in
                    defer { state = nil }
                    return state
                }?.resume(returning: result)
            }
            let loader = Task {
                let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
                finish((tracks.first.map(LoadedTrack.init), false))
            }
            Task {
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled { finish((nil, true)) }
                loader.cancel()
            }
        }
    }
}
