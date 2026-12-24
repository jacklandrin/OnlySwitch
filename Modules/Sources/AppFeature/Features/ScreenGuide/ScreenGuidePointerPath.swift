import CoreGraphics

/// Turns the few points of a stroke into the many places the pointer goes through.
enum ScreenGuidePointerPath {
    static let spacing: CGFloat = 4
    /// At one event per 8 ms, well within the time a pointer step has.
    static let maximumPlaces = 8000

    static func paths(_ strokes: [[CGPoint]], within bounds: CGRect) -> [[CGPoint]] {
        let curves = strokes.map { segments(through: $0, within: bounds) }
        // Measured first: a huge drawing would have millions of places at the usual distance.
        let length = curves.joined().reduce(0) { $0 + $1.length }
        let spacing = max(spacing, length / CGFloat(maximumPlaces))
        return zip(strokes, curves).map { places(on: $1, from: $0, within: bounds, spacing: spacing) }
    }

    /// A centripetal Catmull-Rom curve, which has no loops between uneven points. Two points give a straight line.
    static func places(through points: [CGPoint], within bounds: CGRect) -> [CGPoint] {
        places(on: segments(through: points, within: bounds), from: points, within: bounds, spacing: spacing)
    }

    /// The curve between two neighbouring points of a stroke, which are the middle two of four.
    private struct Segment {
        var knots: [CGPoint]
        var length: CGFloat
    }

    private static func segments(through points: [CGPoint], within bounds: CGRect) -> [Segment] {
        var knots: [CGPoint] = []
        for point in points.map({ clamp($0, to: bounds) }) where point != knots.last { knots.append(point) }
        guard let first = knots.first, let last = knots.last, knots.count > 1 else { return [] }
        // The curve needs a neighbour on each side.
        knots.insert(mirror(knots[1], at: first), at: 0)
        knots.append(mirror(knots[knots.count - 2], at: last))
        return (1..<(knots.count - 2)).map { index in
            let segment = Array(knots[(index - 1)...(index + 2)])
            let samples = (0...16).map { curve(segment, at: CGFloat($0) / 16) }
            return Segment(knots: segment, length: zip(samples, samples.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) })
        }
    }

    private static func places(on segments: [Segment], from points: [CGPoint], within bounds: CGRect, spacing: CGFloat) -> [CGPoint] {
        var result = points.prefix(1).map { clamp($0, to: bounds) }
        for segment in segments {
            let steps = max(1, Int((segment.length / spacing).rounded(.up)))
            for step in 1...steps {
                let place = step == steps ? segment.knots[2]
                    : clamp(curve(segment.knots, at: CGFloat(step) / CGFloat(steps)), to: bounds)
                if place != result.last { result.append(place) }
            }
        }
        return result
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    /// On half points: the reported place is compared with the posted one, so it must not differ by rounding.
    static func clamp(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
        func half(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { min(max((value * 2).rounded() / 2, low), high) }
        return CGPoint(x: half(point.x, bounds.minX, bounds.maxX), y: half(point.y, bounds.minY, bounds.maxY))
    }

    private static func mirror(_ point: CGPoint, at center: CGPoint) -> CGPoint {
        CGPoint(x: 2 * center.x - point.x, y: 2 * center.y - point.y)
    }

    /// Between the two middle points, `time` from 0 to 1. Neighbours are never equal, so nothing is divided by zero.
    private static func curve(_ p: [CGPoint], at time: CGFloat) -> CGPoint {
        var t: [CGFloat] = [0]
        for index in 1...3 { t.append(t[index - 1] + distance(p[index - 1], p[index]).squareRoot()) }
        let now = t[1] + time * (t[2] - t[1])
        func mix(_ a: CGPoint, _ b: CGPoint, _ from: CGFloat, _ to: CGFloat) -> CGPoint {
            let share = (now - from) / (to - from)
            return CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
        }
        let a = (0..<3).map { mix(p[$0], p[$0 + 1], t[$0], t[$0 + 1]) }
        return mix(mix(a[0], a[1], t[0], t[2]), mix(a[1], a[2], t[1], t[3]), t[1], t[2])
    }
}
