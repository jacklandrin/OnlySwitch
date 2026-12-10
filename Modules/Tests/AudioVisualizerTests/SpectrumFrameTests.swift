import Foundation
import Testing
@testable import AudioVisualizer

struct SpectrumFrameTests {
    static let twentyFourBands: [Float] = (0..<24).map { Float($0) / 23 }

    @Test func quantizationRoundTripsWithinOneStep() {
        let input: [Float] = [0, 0.25, 0.5, 0.75, 1]
        let frame = SpectrumFrame(sequence: 1, levels: input, rms: 0.5)
        #expect(frame.levels.count == input.count)
        #expect(frame.unitLevels.count == input.count)
        for (decoded, original) in zip(frame.unitLevels, input) {
            #expect(abs(decoded - original) <= 1 / 255, "\(original) decoded as \(decoded)")
        }
        #expect(abs(frame.unitRMS - 0.5) <= 1 / 255)
    }

    @Test func endpointsQuantizeToExtremeBytes() {
        let frame = SpectrumFrame(sequence: 0, levels: [0, 1], rms: 1)
        #expect(Array(frame.levels) == [0, 255])
        #expect(frame.unitLevels == [0, 1])
        #expect(frame.rms == 255)
        #expect(frame.unitRMS == 1)
    }

    @Test func clampsOutOfRangeAndNaN() {
        let frame = SpectrumFrame(sequence: 2, levels: [-1, 2, .nan, .infinity, -.infinity], rms: .nan)
        #expect(frame.unitLevels == [0, 1, 0, 1, 0])
        #expect(frame.rms == 0)
    }

    @Test(arguments: [Float(-3), 7, .infinity])
    func clampsOutOfRangeRMS(rms: Float) {
        let frame = SpectrumFrame(sequence: 0, levels: [0.5], rms: rms)
        #expect(frame.rms == (rms < 0 ? 0 : 255))
    }

    @Test func newFramesCarryCurrentFormatVersionAndSequence() {
        let frame = SpectrumFrame(sequence: 42, levels: Self.twentyFourBands, rms: 0.1)
        #expect(frame.v == SpectrumFrame.formatVersion)
        #expect(frame.v == 1)
        #expect(frame.seq == 42)
        #expect(frame.isValid)
    }

    @Test func bufferPointerAndArrayInitializersAgree() {
        let fromArray = SpectrumFrame(sequence: 9, levels: Self.twentyFourBands, rms: 0.3)
        let fromBuffer = Self.twentyFourBands.withUnsafeBufferPointer {
            SpectrumFrame(sequence: 9, levels: $0, rms: 0.3)
        }
        #expect(fromArray.levels.count == 24)
        #expect(fromBuffer == fromArray)
    }

    @Test func jsonEncodingIsCompact() throws {
        let frame = SpectrumFrame(sequence: .max, levels: [Float](repeating: 1, count: 24), rms: 1)
        try #require(frame.levels.count == 24)
        // The helper's wire encoder must use `.withoutEscapingSlashes`; base64 of saturated levels is all `/`,
        // which the default encoder would escape to `\/` and double the payload.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let data = try encoder.encode(frame)
        #expect(data.count < 100, "encoded \(data.count) bytes: \(String(decoding: data, as: UTF8.self))")

        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let base64 = try #require(object["levels"] as? String, "levels must encode as a base64 string")
        #expect(Data(base64Encoded: base64) == frame.levels)
        #expect(Set(object.keys) == ["v", "seq", "levels", "rms"])
    }

    @Test(arguments: [UInt32(0), 1, 1_000_000, .max])
    func decodesAndValidates(sequence: UInt32) throws {
        let frame = SpectrumFrame(sequence: sequence, levels: Self.twentyFourBands, rms: 0.4)
        let decoded = try JSONDecoder().decode(SpectrumFrame.self, from: JSONEncoder().encode(frame))
        #expect(decoded == frame)
        #expect(decoded.seq == sequence)
        #expect(decoded.isValid)
    }

    @Test func decodesWireLiteralAndIgnoresUnknownKeys() throws {
        // Locks the wire format: helper and host may be different builds after a Sparkle update.
        let json = #"{"v":1,"seq":7,"levels":"AID/","rms":128,"future":true}"#
        let frame = try JSONDecoder().decode(SpectrumFrame.self, from: Data(json.utf8))
        #expect(frame.seq == 7)
        #expect(Array(frame.levels) == [0, 128, 255])
        #expect(frame.rms == 128)
        #expect(frame.isValid)
    }

    @Test func unknownVersionIsInvalid() {
        var frame = SpectrumFrame(sequence: 1, levels: Self.twentyFourBands, rms: 0)
        frame.v = 9
        #expect(frame.isValid == false)
    }

    @Test(arguments: [0, 65, 200])
    func bandCountOutsideOneToSixtyFourIsInvalid(count: Int) {
        var frame = SpectrumFrame(sequence: 1, levels: [0.5], rms: 0)
        frame.levels = Data(repeating: 10, count: count)
        #expect(frame.isValid == false)
    }

    @Test(arguments: [1, 24, 64])
    func bandCountInsideOneToSixtyFourIsValid(count: Int) {
        let frame = SpectrumFrame(sequence: 1, levels: [Float](repeating: 0.5, count: count), rms: 0)
        #expect(frame.isValid)
    }
}
