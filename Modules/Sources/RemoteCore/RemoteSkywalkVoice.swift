// RemoteSkywalkVoice.swift
import Foundation

/// One piece of something said into the iPhone for Skywalk on the Mac (protocol 1.14, iOS → Mac).
public struct RemoteSkywalkVoiceMessage: Codable, Equatable, Sendable {
    public enum Content: Codable, Equatable, Sendable {
        case begin
        /// 16 kHz mono Int16 little-endian PCM.
        case audio(Data)
        case end
        case cancel
    }

    public let utteranceID: UUID
    public let content: Content

    public init(utteranceID: UUID, content: Content) {
        self.utteranceID = utteranceID
        self.content = content
    }
}

public enum RemoteSkywalkVoiceFailure: String, Codable, Equatable, Sendable, CaseIterable {
    /// The Mac runs a macOS without Skywalk.
    case unsupported
    /// Something has to be set up on the Mac first; Skywalk shows there what.
    case notReady
    case busy
    /// Locked, asleep or switched to another user.
    case locked
    case noSpeech
    /// Skywalk was closed on the Mac, or the audio stopped arriving.
    case interrupted
    case failed

    /// A reason only a newer Mac knows must not close the session.
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .failed
    }
}

public enum RemoteSkywalkVoiceState: Codable, Equatable, Sendable {
    case listening
    case transcribing
    case finished
    case failed(RemoteSkywalkVoiceFailure)
}

/// Mac → iOS.
public struct RemoteSkywalkVoiceStatus: Codable, Equatable, Sendable {
    public let utteranceID: UUID
    public let state: RemoteSkywalkVoiceState

    public init(utteranceID: UUID, state: RemoteSkywalkVoiceState) {
        self.utteranceID = utteranceID
        self.state = state
    }
}

public enum RemoteSkywalkVoiceLimits {
    public static let sampleRate = 16_000
    public static let bytesPerSecond = sampleRate * 2
    /// 100 ms.
    public static let chunkBytes = bytesPerSecond / 10
    /// The Mac refuses more in one message.
    public static let maximumChunkBytes = bytesPerSecond / 2
    /// The phone ends an utterance by itself.
    public static let maximumSeconds = 55
    /// The Mac accepts no more audio than this for one utterance.
    public static let maximumUtteranceBytes = bytesPerSecond * 60

    /// Whole samples, not empty, not too many.
    public static func isValidChunk(_ data: Data) -> Bool {
        !data.isEmpty && data.count.isMultiple(of: 2) && data.count <= maximumChunkBytes
    }
}
