import Foundation

/// Compact spectrum payload sent from the playback helper to the host.
public struct SpectrumFrame: Codable, Sendable, Equatable {
    public static let formatVersion: UInt8 = 1
    public static let supportedBandCounts = 1...64
    public var v: UInt8
    public var seq: UInt32
    /// One byte per band, 0...255.
    public var levels: Data
    public var rms: UInt8

    /// Clamps to 0...1; NaN becomes 0.
    public init(sequence: UInt32, levels: UnsafeBufferPointer<Float>, rms: Float) {
        v = Self.formatVersion
        seq = sequence
        self.levels = Data(count: levels.count)
        self.levels.withUnsafeMutableBytes { bytes in
            for index in 0..<levels.count { bytes[index] = Self.quantize(levels[index]) }
        }
        self.rms = Self.quantize(rms)
    }

    public init(sequence: UInt32, levels: [Float], rms: Float) {
        self = levels.withUnsafeBufferPointer { SpectrumFrame(sequence: sequence, levels: $0, rms: rms) }
    }

    /// Bytes divided by 255.
    public var unitLevels: [Float] { levels.map { Float($0) / 255 } }
    public var unitRMS: Float { Float(rms) / 255 }
    /// Rejects unknown versions and band counts outside 1...64.
    public var isValid: Bool {
        v == Self.formatVersion && Self.supportedBandCounts.contains(levels.count)
    }

    private static func quantize(_ value: Float) -> UInt8 {
        if value.isNaN { return 0 }
        return UInt8((min(max(value, 0), 1) * 255).rounded())
    }
}
