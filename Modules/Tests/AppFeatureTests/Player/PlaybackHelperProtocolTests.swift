import Testing
import Foundation
import AudioVisualizer
@testable import AppFeature

/// The exact event shape a v1 host decodes. Proves old hosts tolerate v2 helper output.
private struct LegacyPlaybackHelperEventV1: Decodable {
    var trackInfo: String?
    var spectra: [[Float]]?
    var isBuffering: Bool?
    var isReady: Bool?
    var hasFailed: Bool?
    var playbackID: UUID?
}

struct PlaybackHelperProtocolTests {
    private static let playbackID = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00CF4FC964FF")!

    /// 24 full-scale bands quantize to 0xFF bytes, whose base64 is all `/`.
    private static let fullScaleFrame = SpectrumFrame(sequence: 4_294_967_295, levels: [Float](repeating: 1, count: 24), rms: 1)

    private func encode(_ value: some Encodable) throws -> Data {
        try PlaybackHelperJSON.makeEncoder().encode(value)
    }

    private func decodeEvent(_ json: String) throws -> PlaybackHelperEvent {
        try JSONDecoder().decode(PlaybackHelperEvent.self, from: Data(json.utf8))
    }

    // MARK: - Framing

    @Test func helperFramingPreservesFragmentedCommandsAndSeparatesMultipleFrames() throws {
        var framer = PlaybackHelperLineFramer()
        #expect(try framer.append(Data("{\"action\":\"pau".utf8)).isEmpty)
        let frames = try framer.append(Data("se\"}\n{\"action\":\"stop\"}\npartial".utf8))
        #expect(frames.map { String(decoding: $0, as: UTF8.self) } == ["{\"action\":\"pause\"}", "{\"action\":\"stop\"}"])
        #expect(try framer.append(Data()).isEmpty)
        #expect(try framer.append(Data(" tail\n".utf8)) == [Data("partial tail".utf8)])
    }

    @Test func helperFramingAcceptsMaximumSizeFrame() throws {
        var framer = PlaybackHelperLineFramer()
        let payload = Data(repeating: 120, count: PlaybackHelperLineFramer.maximumFrameSize)
        #expect(try framer.append(payload).isEmpty)
        #expect(try framer.append(Data([10])) == [payload])
    }

    @Test(arguments: [false, true])
    func helperFramingRejectsOversizedCompleteAndPartialFrames(hasNewline: Bool) {
        var framer = PlaybackHelperLineFramer()
        var payload = Data(repeating: 120, count: PlaybackHelperLineFramer.maximumFrameSize + 1)
        if hasNewline { payload.append(10) }
        #expect(throws: PlaybackHelperLineFramer.Failure.self) {
            try framer.append(payload)
        }
    }

    // MARK: - Commands

    @Test func helperPlayCommandPreservesPlaybackConfiguration() throws {
        let command = PlaybackHelperCommand(action: .play, url: "https://example.com/live.m3u8",
                                            isNoise: false, volume: 0.35, usesWaveform: true, isVisible: true,
                                            playbackID: Self.playbackID)
        let decoded = try JSONDecoder().decode(PlaybackHelperCommand.self, from: encode(command))
        #expect(decoded.action == .play)
        #expect(decoded.url == command.url)
        #expect(decoded.isNoise == false)
        #expect(decoded.volume == 0.35)
        #expect(decoded.usesWaveform == true)
        #expect(decoded.isVisible == true)
        #expect(decoded.playbackID == Self.playbackID)
    }

    @Test(arguments: [PlaybackHelperCommand.Action.pause, .stop, .volume, .visible, .shutdown])
    func helperControlCommandsDecodeWithoutPlaybackURL(action: PlaybackHelperCommand.Action) throws {
        let command = PlaybackHelperCommand(action: action)
        let decoded = try JSONDecoder().decode(PlaybackHelperCommand.self, from: encode(command))
        #expect(decoded.action == action)
        #expect(decoded.url == nil)
    }

    @Test func helperProtocolRejectsUnknownCommands() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(PlaybackHelperCommand.self, from: Data("{\"action\":\"execute\"}".utf8))
        }
    }

    @Test func commandRoundTripIsEqual() throws {
        let command = PlaybackHelperCommand(action: .play, url: "https://example.com/stream", isNoise: false,
                                            volume: 0.5, isVisible: true, playbackID: Self.playbackID)
        let decoded = try JSONDecoder().decode(PlaybackHelperCommand.self, from: encode(command))
        #expect(decoded == command)
    }

    @Test func commandsDifferingByPlaybackIDAreNotEqual() {
        let first = PlaybackHelperCommand(action: .play, url: "https://example.com/stream", playbackID: Self.playbackID)
        var second = first
        second.playbackID = UUID()
        #expect(first != second)
    }

    @Test func v1PlayCommandLiteralStillDecodes() throws {
        let json = #"{"action":"play","url":"https://example.com/a.mp3","isNoise":false,"volume":0.8,"usesWaveform":true,"isVisible":false}"#
        let decoded = try JSONDecoder().decode(PlaybackHelperCommand.self, from: Data(json.utf8))
        #expect(decoded == PlaybackHelperCommand(action: .play, url: "https://example.com/a.mp3", isNoise: false,
                                                 volume: 0.8, usesWaveform: true, isVisible: false))
    }

    // MARK: - Events

    @Test func v2EventRoundTripsSpectrumPhaseAndAvailability() throws {
        var event = PlaybackHelperEvent()
        event.phase = .playing
        event.trackInfo = "Artist - Song"
        event.spectrum = Self.fullScaleFrame
        event.analysisAvailable = false
        event.failureReason = "no audio track"
        event.playbackID = Self.playbackID

        let decoded = try JSONDecoder().decode(PlaybackHelperEvent.self, from: encode(event))

        #expect(decoded.phase == .playing)
        #expect(decoded.trackInfo == "Artist - Song")
        #expect(decoded.spectrum == Self.fullScaleFrame)
        #expect(decoded.analysisAvailable == false)
        #expect(decoded.failureReason == "no audio track")
        #expect(decoded.playbackID == Self.playbackID)
    }

    @Test(arguments: [PlaybackHelperEvent.Phase.connecting, .buffering, .playing, .stalled, .failed, .ended])
    func everyPhaseRoundTrips(phase: PlaybackHelperEvent.Phase) throws {
        var event = PlaybackHelperEvent()
        event.phase = phase
        let decoded = try JSONDecoder().decode(PlaybackHelperEvent.self, from: encode(event))
        #expect(decoded.phase == phase)
    }

    @Test func readyEventCarriesProtocolVersion() throws {
        #expect(PlaybackHelperEvent.currentProtocolVersion == 2)
        var event = PlaybackHelperEvent()
        event.isReady = true
        event.protocolVersion = PlaybackHelperEvent.currentProtocolVersion
        let json = String(decoding: try encode(event), as: UTF8.self)
        #expect(json.contains(#""protocolVersion":2"#))
        let decoded = try JSONDecoder().decode(PlaybackHelperEvent.self, from: Data(json.utf8))
        #expect(decoded.isReady == true)
        #expect(decoded.protocolVersion == 2)
    }

    @Test func v1ReadyEventHasNoProtocolVersion() throws {
        let decoded = try decodeEvent(#"{"isReady":true}"#)
        #expect(decoded.isReady == true)
        #expect(decoded.protocolVersion == nil)
    }

    @Test func v1EventWithSpectraKeyStillDecodes() throws {
        let decoded = try decodeEvent(#"{"spectra":[[0.1]],"isBuffering":true}"#)
        #expect(decoded.isBuffering == true)
        #expect(decoded.spectrum == nil)
    }

    @Test func v1EventFieldsStillDecode() throws {
        let json = #"{"trackInfo":"Station — Artist","isBuffering":false,"isReady":true,"hasFailed":true,"playbackID":"6F9619FF-8B86-D011-B42D-00CF4FC964FF"}"#
        let decoded = try decodeEvent(json)
        #expect(decoded.trackInfo == "Station — Artist")
        #expect(decoded.isBuffering == false)
        #expect(decoded.isReady == true)
        #expect(decoded.hasFailed == true)
        #expect(decoded.playbackID == Self.playbackID)
    }

    @Test func unknownPhaseDecodesAsNilWithoutFailingTheEvent() throws {
        let decoded = try decodeEvent(#"{"phase":"rebooting","trackInfo":"Artist - Song","isReady":true}"#)
        #expect(decoded.phase == nil)
        #expect(decoded.trackInfo == "Artist - Song")
        #expect(decoded.isReady == true)
    }

    @Test func unknownEventKeysAreIgnored() throws {
        let decoded = try decodeEvent(#"{"isReady":true,"futureField":{"nested":[1,2]},"anotherOne":"x"}"#)
        #expect(decoded.isReady == true)
    }

    @Test func v2EventDecodesInV1ShapeIgnoringUnknownKeys() throws {
        var event = PlaybackHelperEvent()
        event.protocolVersion = PlaybackHelperEvent.currentProtocolVersion
        event.isReady = true
        event.phase = .buffering
        event.trackInfo = "Artist - Song"
        event.spectrum = Self.fullScaleFrame
        event.analysisAvailable = true
        event.failureReason = "none"
        event.playbackID = Self.playbackID
        let data = try encode(event)
        // Guard against a vacuous pass: the v2 keys must actually be on the wire.
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains(#""phase""#))
        #expect(json.contains(#""spectrum""#))

        let legacy = try JSONDecoder().decode(LegacyPlaybackHelperEventV1.self, from: data)

        #expect(legacy.trackInfo == "Artist - Song")
        #expect(legacy.isReady == true)
        #expect(legacy.playbackID == Self.playbackID)
        #expect(legacy.spectra == nil)
    }

    // MARK: - Size and encoding

    @Test func spectrumEventFitsWellUnderFrameLimit() throws {
        var event = PlaybackHelperEvent()
        event.spectrum = Self.fullScaleFrame
        event.playbackID = Self.playbackID
        let data = try encode(event)
        let decoded = try JSONDecoder().decode(PlaybackHelperEvent.self, from: data)
        try #require(decoded.spectrum == Self.fullScaleFrame)
        #expect(data.count < 256)
        #expect(data.count < PlaybackHelperLineFramer.maximumFrameSize)
    }

    @Test func encoderDoesNotEscapeSlashes() throws {
        #expect(PlaybackHelperJSON.makeEncoder().outputFormatting.contains(.withoutEscapingSlashes))
        var event = PlaybackHelperEvent()
        event.spectrum = Self.fullScaleFrame
        let json = String(decoding: try encode(event), as: UTF8.self)
        #expect(json.contains("////"))
        #expect(json.contains(#"\/"#) == false)
    }

    @Test func encodedEventIsSingleLine() throws {
        var event = PlaybackHelperEvent()
        event.trackInfo = "Line one\nLine two"
        event.spectrum = Self.fullScaleFrame
        let data = try encode(event)
        #expect(data.contains(10) == false)
    }

    // MARK: - Spectrum tap plan (Task 8)

    @Test(arguments: [
        (1, false, SpectrumTapPlan.install),
        (2, false, .install),
        (0, false, .unavailable),   // HLS reports no audio tracks
        (0, true, .unavailable)
    ])
    func spectrumTapPlan(audioTrackCount: Int, timedOut: Bool, expected: SpectrumTapPlan) {
        #expect(SpectrumTapPlan.decide(audioTrackCount: audioTrackCount, timedOut: timedOut) == expected)
    }
}
