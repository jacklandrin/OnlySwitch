import CoreGraphics
import Foundation

/// One broad, softly feathered light field anchored below the lower edge.
public struct AmbientGlow: Equatable, Sendable {
    public var center: CGPoint
    public var radii: CGSize
    public var opacity: Double
    public var paletteIndex: Int
}

/// Restrained atmosphere: actual band levels change only a shallow region along the bottom.
public enum AmbientGlowGeometry {
    public static func fields(levels: [Float], energy: Float, time: Double, size: CGSize,
                              isIdle: Bool, reduceMotion: Bool, opacityLevels: [Float]? = nil, heightLevels: [Float]? = nil) -> [AmbientGlow] {
        let width = Double(size.width), height = Double(size.height)
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return [] }
        let regions = AmbientGlowBands.means(levels)
        let time = time.isFinite ? time : 0
        return regions.enumerated().map { index, regionalLevel in
            let level = isIdle ? 0 : regionalLevel
            let heightResponse = heightLevels.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? 0.2
            let heightSignal = Float(AmbientGlowBands.unit(Double(heightResponse)))
            let extraHeight = isIdle || reduceMotion ? 0 : 0.45 * Double(heightSignal - 0.2)
            let shapeLevel = reduceMotion ? 0.35 : AmbientGlowBands.unit(level + extraHeight)
            let motion = reduceMotion || isIdle ? 0 : sin(time * 0.22 + Double(index) * 2.1) * level
            // Keep the lower edges and original maximum rise; nominal response preserves the steady height.
            let edgeScale = index == 1 ? 1.0 : 0.65
            let radiusY = height * (0.11 + 0.29 * shapeLevel) * edgeScale
            // Intensity uses its gentler response independently of height excursions.
            let response = opacityLevels.flatMap { $0.indices.contains(index) ? Double($0[index]) : nil }
            let opacityLevel = isIdle ? 0 : AmbientGlowBands.unit(response ?? level)
            return AmbientGlow(
                center: CGPoint(x: width * (0.1 + Double(index) * 0.4) + motion * width * 0.004,
                                y: height + radiusY * 0.1 + motion * height * 0.004),
                radii: CGSize(width: width * 0.5, height: radiusY),
                opacity: 0.025 + opacityLevel * 0.4,
                paletteIndex: index
            )
        }
    }

}
