import SwiftUI

public extension EnvironmentValues {
    @Entry var ambientGlowOpacityGain: Double = 1
    @Entry var ambientGlowFrameInterval: Double = WaveformSchedule.frameInterval
}

/// Soft bottom light only: broad Gaussian fields, a glow-layer blur, then an upward transparency fade.
public struct AmbientGlowCanvas: View {
    public var output: SpectrumInterpolator.Output
    public var time: Double
    public var reduceMotion: Bool
    public var opacityLevels: [Float]?
    public var heightLevels: [Float]?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.ambientGlowOpacityGain) private var opacityGain

    public init(output: SpectrumInterpolator.Output, time: Double, reduceMotion: Bool, opacityLevels: [Float]? = nil, heightLevels: [Float]? = nil) {
        self.output = output
        self.time = time
        self.reduceMotion = reduceMotion
        self.opacityLevels = opacityLevels
        self.heightLevels = heightLevels
    }

    public var body: some View {
        let dark = colorScheme == .dark
        let gain = opacityGain * (dark ? 1.35 : 1.45)
        Canvas { context, size in
            let fields = AmbientGlowGeometry.fields(levels: output.levels, energy: output.energy,
                time: time, size: size, isIdle: output.isIdle, reduceMotion: reduceMotion, opacityLevels: opacityLevels, heightLevels: heightLevels)
            for field in fields {
                let color = Self.color(field.paletteIndex, dark: dark)
                let opacity = min(1, max(0, field.opacity * gain))
                var light = context
                light.translateBy(x: field.center.x, y: field.center.y)
                light.scaleBy(x: field.radii.width, y: field.radii.height)
                light.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                    with: .radialGradient(Gradient(stops: [
                        .init(color: color.opacity(opacity), location: 0),
                        .init(color: color.opacity(opacity * 0.74), location: 0.28),
                        .init(color: color.opacity(opacity * 0.3), location: 0.55),
                        .init(color: color.opacity(opacity * 0.055), location: 0.8),
                        .init(color: .clear, location: 1),
                    ]), center: .zero, startRadius: 0, endRadius: 1))
            }
        }
        // Blur is limited to this decorative glow layer, never the controls or popover material.
        .blur(radius: 8)
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .clear, location: 0.5),
            .init(color: .white.opacity(0.08), location: 0.65),
            .init(color: .white.opacity(0.45), location: 0.8),
            .init(color: .white, location: 1),
        ], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private static func color(_ index: Int, dark: Bool) -> Color {
        if dark {
            switch index {
            case 0: Color(red: 0.95, green: 0.16, blue: 0.48)
            case 1: Color(red: 0.49, green: 0.23, blue: 0.95)
            default: Color(red: 0.12, green: 0.47, blue: 0.9)
            }
        } else {
            switch index {
            case 0: Color(red: 0.62, green: 0.06, blue: 0.32)
            case 1: Color(red: 0.36, green: 0.1, blue: 0.64)
            default: Color(red: 0.035, green: 0.3, blue: 0.59)
            }
        }
    }
}
