import AudioVisualizer
import Foundation

/// A bounded, newline-delimited protocol carried only over this app's child-process pipes.
struct PlaybackHelperCommand: Codable, Sendable, Equatable {
    enum Action: String, Codable, Sendable { case play, pause, stop, volume, visible, shutdown }
    var action: Action
    var url: String?
    var isNoise: Bool?
    var volume: Float?
    /// Deprecated: decoded for compatibility and ignored by v2 helpers.
    var usesWaveform: Bool?
    /// v2 meaning: spectrum analysis demand.
    var isVisible: Bool?
    var playbackID: UUID?
}

struct PlaybackHelperEvent: Codable, Sendable {
    static let currentProtocolVersion = 2
    enum Phase: String, Codable, Sendable { case connecting, buffering, playing, stalled, failed, ended }

    /// Only on the ready event; a missing value means protocol version 1.
    var protocolVersion: Int?
    var isReady: Bool?
    var phase: Phase?
    var trackInfo: String?
    var spectrum: SpectrumFrame?
    /// False for HLS / no audio track / unsupported tap format.
    var analysisAvailable: Bool?
    /// Developer-facing only, never shown in UI.
    var failureReason: String?
    var playbackID: UUID?
    // v1 compatibility: a v2 host still decodes v1 helpers' events, and v1 hosts still understand v2 helpers.
    var isBuffering: Bool?
    var hasFailed: Bool?

    private enum CodingKeys: String, CodingKey {
        case protocolVersion, isReady, phase, trackInfo, spectrum, analysisAvailable, failureReason
        case playbackID, isBuffering, hasFailed
    }
}

extension PlaybackHelperEvent {
    /// Decodes leniently: an unknown phase or an undecodable spectrum becomes `nil` instead of
    /// failing the whole event, so a newer helper cannot make an older host drop track titles.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        protocolVersion = try container.decodeIfPresent(Int.self, forKey: .protocolVersion)
        isReady = try container.decodeIfPresent(Bool.self, forKey: .isReady)
        phase = (try? container.decodeIfPresent(Phase.self, forKey: .phase)) ?? nil
        trackInfo = try container.decodeIfPresent(String.self, forKey: .trackInfo)
        spectrum = (try? container.decodeIfPresent(SpectrumFrame.self, forKey: .spectrum)) ?? nil
        analysisAvailable = try container.decodeIfPresent(Bool.self, forKey: .analysisAvailable)
        failureReason = try container.decodeIfPresent(String.self, forKey: .failureReason)
        playbackID = try container.decodeIfPresent(UUID.self, forKey: .playbackID)
        isBuffering = try container.decodeIfPresent(Bool.self, forKey: .isBuffering)
        hasFailed = try container.decodeIfPresent(Bool.self, forKey: .hasFailed)
    }
}

/// JSON coding shared by the helper's event writer and the host's command writer.
enum PlaybackHelperJSON {
    /// `.withoutEscapingSlashes` keeps base64 spectrum payloads short (`/` is a base64 digit).
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return encoder
    }
}

struct PlaybackHelperLineFramer: Sendable {
    enum Failure: Error { case oversizedFrame }
    static let maximumFrameSize = 262_144
    private var buffer = Data()

    mutating func append(_ data: Data) throws -> [Data] {
        buffer.append(data)
        var frames: [Data] = []
        while let newline = buffer.firstIndex(of: 10) {
            guard buffer.distance(from: buffer.startIndex, to: newline) <= Self.maximumFrameSize else {
                throw Failure.oversizedFrame
            }
            frames.append(Data(buffer[..<newline]))
            buffer.removeSubrange(...newline)
        }
        guard buffer.count <= Self.maximumFrameSize else { throw Failure.oversizedFrame }
        return frames
    }
}

