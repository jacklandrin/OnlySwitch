import Foundation

public enum NowPlayingCommand: Hashable, Sendable { case playPause, next, previous }

public enum NowPlayingAccess: Equatable, Sendable {
    case notRequired, granted, notDetermined, denied, appNotRunning, unavailable
}

public enum NowPlayingArtwork: Equatable, Sendable {
    case image(Data)
    case remote(URL)
    case symbol(String)
}

public struct NowPlayingProgress: Equatable, Sendable {
    public var elapsed: TimeInterval
    public var duration: TimeInterval
    public var capturedAt: Date

    public init(elapsed: TimeInterval, duration: TimeInterval, capturedAt: Date) {
        self.elapsed = elapsed; self.duration = duration; self.capturedAt = capturedAt
    }

    /// Elapsed time at `date`, assuming playback continued since capture.
    public func elapsed(at date: Date, isPlaying: Bool) -> TimeInterval {
        guard duration > 0 else { return 0 }
        let value = isPlaying ? elapsed + date.timeIntervalSince(capturedAt) : elapsed
        return min(max(value, 0), duration)
    }
}

public struct NowPlayingSnapshot: Equatable, Sendable {
    public var source: OnlyControlMediaSource
    /// `nil` renders "Not Playing".
    public var title: String?
    public var subtitle: String?
    public var artwork: NowPlayingArtwork?
    public var isPlaying: Bool
    public var progress: NowPlayingProgress?
    public var commands: Set<NowPlayingCommand>
    public var access: NowPlayingAccess

    public init(
        source: OnlyControlMediaSource, title: String?, subtitle: String?, artwork: NowPlayingArtwork?,
        isPlaying: Bool, progress: NowPlayingProgress?, commands: Set<NowPlayingCommand>, access: NowPlayingAccess
    ) {
        self.source = source; self.title = title; self.subtitle = subtitle; self.artwork = artwork
        self.isPlaying = isPlaying; self.progress = progress; self.commands = commands; self.access = access
    }

    public static func idle(_ source: OnlyControlMediaSource, access: NowPlayingAccess) -> Self {
        .init(source: source, title: nil, subtitle: nil, artwork: nil, isPlaying: false,
              progress: nil, commands: [], access: access)
    }
}
