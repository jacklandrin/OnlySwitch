import Foundation

public enum MusicSpectrumSource: Sendable, Equatable {
    case appleMusic, spotify

    public static func select(appleMusic: Bool, spotify: Bool) -> Self? {
        if appleMusic { return .appleMusic }
        return spotify ? .spotify : nil
    }
}

/// Keep a single sequence across capture restarts and simulated frames.
public struct MusicSpectrum: Sendable {
    private var sequence: UInt32 = 0
    private var lastSignal: Double?

    public init() {}

    public mutating func next(_ input: SpectrumFrame?, at time: Double) -> SpectrumFrame? {
        guard time.isFinite else { return nil }
        if var frame = input, frame.isValid, frame.rms > 0 || frame.levels.contains(where: { $0 > 0 }) {
            lastSignal = time
            sequence &+= 1
            frame.seq = sequence
            return frame
        }
        // Some protected streams deliver buffers of zeros instead of failing setup.
        if let lastSignal, time - lastSignal < SpectrumInterpolator.staleAfter { return nil }
        sequence &+= 1
        let pulse = pow(0.5 + 0.5 * sin(time * 10.4), 3)
        let levels = (0..<SpectrumBandLayout.defaultBandCount).map { index -> Float in
            let phase = Double(index) * 0.35
            let swell = 0.31 + 0.15 * sin(time * 3.1 + phase)
            let ripple = 0.09 * sin(time * 5.3 - phase * 1.7)
            return Float(swell + ripple + 0.28 * pulse * exp(-phase * 0.4))
        }
        return SpectrumFrame(sequence: sequence, levels: levels, rms: Float(0.13 + 0.24 * pulse))
    }
}
