import Foundation

/// Shared overlapping low/mid/high regions for height and audio-relative brightness.
enum AmbientGlowBands {
    static func means(_ levels: [Float]) -> [Double] {
        let values = levels.map { unit(Double($0)) }
        guard values.isEmpty == false else { return [0, 0, 0] }
        return [(0.0, 0.42), (0.25, 0.75), (0.58, 1.0)].map { lower, upper in
            let start = min(Int(Double(values.count) * lower), values.count - 1)
            let end = min(max(start + 1, Int(ceil(Double(values.count) * upper))), values.count)
            return values[start..<end].reduce(0,+) / Double(end - start)
        }
    }

    static func unit(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
}
