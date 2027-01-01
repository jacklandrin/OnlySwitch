public struct RemoteProtocolVersion: Codable, Equatable, Sendable {
    public static let current = Self(major: 1, minor: 16)

    public let major: UInt16
    public let minor: UInt16

    public init(major: UInt16, minor: UInt16) {
        self.major = major
        self.minor = minor
    }

    public func isCompatible(with other: Self) -> Bool {
        negotiated(with: other) != nil
    }

    public func negotiated(with other: Self) -> Self? {
        guard major == other.major else { return nil }
        return Self(major: major, minor: min(minor, other.minor))
    }

    public var supportsAuthenticatedRevocation: Bool { minor >= 1 }
    public var supportsTransactionalPairing: Bool { minor >= 2 }
    /// Mixer messages are only valid after both peers negotiated this capability.
    public var supportsSoundMixerRemote: Bool { minor >= 3 }
    /// System Monitor messages are only valid after both peers negotiated this capability.
    public var supportsSystemMonitorRemote: Bool { minor >= 4 }
    /// Codex usage messages are only valid after both peers negotiated this capability.
    public var supportsCodexUsageRemote: Bool { minor >= 5 }
    public var supportsClaudeUsageRemote: Bool { minor >= 7 }
    /// Aphrodite library transfer messages require bounded chunk support.
    public var supportsAphroditeRemote: Bool { minor >= 6 }
    /// Streamed Sound Mixer tab with equalizer and output routing.
    public var supportsSoundMixerTabRemote: Bool { minor >= 8 }
    /// Streamed display brightness control.
    public var supportsBrightnessRemote: Bool { minor >= 8 }
    /// Screenshot library stream, thumbnails, chunked originals and delete.
    public var supportsScreenshotsRemote: Bool { minor >= 9 }
    /// Screen recordings in the screenshot library (larger, file-assembled originals).
    public var supportsScreenRecordingsRemote: Bool { minor >= 10 }
    /// Named equalizer presets in Sound Mixer snapshots and commands.
    public var supportsEqualizerPresetsRemote: Bool { minor >= 11 }
    /// Trackpad tab: batched pointer, scroll, click, zoom and system-gesture events.
    public var supportsTrackpadRemote: Bool { minor >= 12 }
    /// Now-playing details in control statuses and `RemoteControlAction.media` transport commands.
    public var supportsMediaRemote: Bool { minor >= 13 }
    /// The iPhone as a microphone for Skywalk.
    public var supportsSkywalkVoiceRemote: Bool { minor >= 14 }
    /// Streamed menu bar spacing, and restarting the apps that still use the old one.
    public var supportsMenuBarSpacingRemote: Bool { minor >= 15 }
    /// Home Assistant entities of the Mac and their control.
    public var supportsHomeAssistantRemote: Bool { minor >= 16 }
}
