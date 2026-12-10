import Foundation

/// One audio response is shared between stronger height excursions and gentler intensity changes.
/// The original spectrum remains the source of the steady geometry.
public struct AmbientGlowFrame: Equatable, Sendable {
    public var spectrum: SpectrumInterpolator.Output
    public var opacityLevels: [Float]
    public var heightLevels: [Float]

    public init(spectrum: SpectrumInterpolator.Output, responseLevels: [Float]) {
        self.spectrum = spectrum
        heightLevels = responseLevels.map { spectrum.isIdle ? 0 : Float(AmbientGlowBands.unit(Double($0))) }
        opacityLevels = heightLevels.map { $0 == 0 ? 0 : 0.2 + ($0 - 0.2) * 0.8 }
    }
}
