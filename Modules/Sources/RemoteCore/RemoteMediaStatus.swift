import Foundation

public enum RemoteMediaCommand: String, Codable, CaseIterable, Hashable, Sendable {
    case playPause, next, previous
}

/// Mirrors OnlyControl's `NowPlayingAccess`; unknown values decode as `.unavailable`.
public enum RemoteMediaAccess: String, Codable, Hashable, Sendable {
    case notRequired, granted, notDetermined, denied, appNotRunning, unavailable
}

public enum RemoteMediaLimits {
    public static let maximumTextLength = 200
    public static let maximumArtworkBytes = 32 * 1024
    public static let maximumArtworkPixelSize = 120
    public static let maximumDigestLength = 64
}

/// A Mac-made thumbnail. `data` is omitted when this session already received the same `digest`.
public struct RemoteMediaArtwork: Codable, Equatable, Sendable {
    public let digest: String
    public let data: Data?

    public init(digest: String, data: Data?) {
        self.digest = String(digest.prefix(RemoteMediaLimits.maximumDigestLength))
        self.data = data.flatMap { $0.isEmpty || $0.count > RemoteMediaLimits.maximumArtworkBytes ? nil : $0 }
    }

    private enum CodingKeys: String, CodingKey { case digest, data }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(digest: try container.decode(String.self, forKey: .digest),
                  data: try container.decodeIfPresent(Data.self, forKey: .data))
    }

    public var withoutData: Self { .init(digest: digest, data: nil) }
}

/// Now-playing details for Radio Player, Apple Music and Spotify (protocol 1.13).
public struct RemoteMediaStatus: Codable, Equatable, Sendable {
    public let title: String?
    public let subtitle: String?
    public let isPlaying: Bool
    public let commands: Set<RemoteMediaCommand>
    public let access: RemoteMediaAccess
    public let artwork: RemoteMediaArtwork?

    public init(
        title: String?, subtitle: String?, isPlaying: Bool,
        commands: Set<RemoteMediaCommand>, access: RemoteMediaAccess, artwork: RemoteMediaArtwork?
    ) {
        self.title = Self.clean(title)
        self.subtitle = Self.clean(subtitle)
        self.isPlaying = isPlaying
        self.commands = commands
        self.access = access
        self.artwork = artwork
    }

    public func replacingArtwork(_ artwork: RemoteMediaArtwork?) -> Self {
        .init(title: title, subtitle: subtitle, isPlaying: isPlaying, commands: commands, access: access, artwork: artwork)
    }

    private enum CodingKeys: String, CodingKey { case title, subtitle, isPlaying, commands, access, artwork }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawCommands = try container.decodeIfPresent([String].self, forKey: .commands) ?? []
        let rawAccess = try container.decodeIfPresent(String.self, forKey: .access)
        self.init(
            title: try container.decodeIfPresent(String.self, forKey: .title),
            subtitle: try container.decodeIfPresent(String.self, forKey: .subtitle),
            isPlaying: try container.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false,
            commands: Set(rawCommands.compactMap(RemoteMediaCommand.init(rawValue:))),
            access: rawAccess.flatMap(RemoteMediaAccess.init(rawValue:)) ?? .unavailable,
            artwork: try? container.decodeIfPresent(RemoteMediaArtwork.self, forKey: .artwork)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(subtitle, forKey: .subtitle)
        try container.encode(isPlaying, forKey: .isPlaying)
        try container.encode(RemoteMediaCommand.allCases.filter(commands.contains).map(\.rawValue), forKey: .commands)
        try container.encode(access, forKey: .access)
        try container.encodeIfPresent(artwork, forKey: .artwork)
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), trimmed.isEmpty == false else { return nil }
        return String(trimmed.prefix(RemoteMediaLimits.maximumTextLength))
    }
}
