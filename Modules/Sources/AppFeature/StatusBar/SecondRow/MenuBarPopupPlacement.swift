import CoreGraphics

/// Geometry for moving a popup below the clicked second row icon.
enum MenuBarPopupPlacement {
    /// Cocoa global coordinates, except `primaryMaxY`, the height of the main display.
    struct Anchor: Equatable, Sendable {
        let icon: CGRect
        let row: CGRect
        let visible: CGRect
        let primaryMaxY: CGFloat
    }

    /// Returns a position with the AX origin at the top left of the main display.
    static func origin(size: CGSize, anchor: Anchor, gap: CGFloat = 4) -> CGPoint {
        // A scrolled icon counts with its visible part, or the nearest end of the row.
        let low = max(anchor.icon.minX, anchor.row.minX)
        let high = min(anchor.icon.maxX, anchor.row.maxX)
        let center = low <= high
            ? (low + high) / 2
            : (anchor.icon.maxX < anchor.row.minX ? anchor.row.minX : anchor.row.maxX)
        let x = max(anchor.visible.minX, min(center - size.width / 2, anchor.visible.maxX - size.width))
        let top = min(anchor.visible.maxY, max(anchor.row.minY - gap, anchor.visible.minY + size.height))
        return CGPoint(x: x, y: anchor.primaryMaxY - top)
    }

    /// The top left corner of a menu, in Cocoa coordinates.
    static func menuLocation(size: CGSize, anchor: Anchor) -> CGPoint {
        let origin = origin(size: size, anchor: anchor)
        return CGPoint(x: origin.x, y: anchor.primaryMaxY - origin.y)
    }

    /// Bounds the writes, so an app that insists on its own position wins.
    struct Attempts {
        private var count = 0

        mutating func next(current: CGPoint, target: CGPoint, elapsed: Duration) -> CGPoint? {
            guard elapsed <= .milliseconds(500), count < 3,
                  abs(current.x - target.x) > 0.5 || abs(current.y - target.y) > 0.5 else { return nil }
            count += 1
            return target
        }
    }
}
