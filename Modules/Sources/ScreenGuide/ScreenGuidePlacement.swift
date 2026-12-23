import CoreGraphics

/// Finds room beside something on screen. All rectangles are in AppKit coordinates.
public enum ScreenGuidePlacement {
    public static func frame(
        size: CGSize, beside target: CGRect, avoiding others: [CGRect] = [], in visible: CGRect, gap: CGFloat = 12
    ) -> CGRect {
        let centered = CGPoint(x: target.midX - size.width / 2, y: target.midY - size.height / 2)
        let candidates = [
            CGPoint(x: target.maxX + gap, y: centered.y),
            CGPoint(x: target.minX - gap - size.width, y: centered.y),
            CGPoint(x: centered.x, y: target.minY - gap - size.height),
            CGPoint(x: centered.x, y: target.maxY + gap),
        ].map { clamped(CGRect(origin: $0, size: size), to: visible) }
        let obstacles = [target] + others
        // `min(by:)` keeps the first of equals, so the order above is the preference.
        return candidates.min { overlap($0, obstacles) < overlap($1, obstacles) } ?? candidates[0]
    }

    public static func clamped(_ frame: CGRect, to visible: CGRect) -> CGRect {
        var result = frame
        result.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
        result.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
        return result
    }

    private static func overlap(_ frame: CGRect, _ obstacles: [CGRect]) -> CGFloat {
        obstacles.reduce(0) { sum, obstacle in
            let shared = frame.intersection(obstacle)
            return shared.isNull ? sum : sum + shared.width * shared.height
        }
    }
}
