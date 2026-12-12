public extension RemoteControlID {
    /// `SwitchType.legacyIdentifier` values; these built-ins (and Back Noises, `536870912`) carry `RemoteControlStatus.media` (protocol 1.13).
    static let radioPlayer = Self(kind: .builtIn, value: "8192")
    static let appleMusicPlayer = Self(kind: .builtIn, value: "33554432")
    static let spotifyPlayer = Self(kind: .builtIn, value: "16777216")
    static let backNoisesPlayer = Self(kind: .builtIn, value: "536870912")
    static let mediaPlayers: [Self] = [.radioPlayer, .appleMusicPlayer, .spotifyPlayer, .backNoisesPlayer]

    var isMediaPlayer: Bool { Self.mediaPlayers.contains(self) }
}
