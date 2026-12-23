import CoreGraphics

/// Global rectangles use the CG/AX convention: points, top-left origin of the primary display.
public enum ScreenGuideGeometry {
    public static func appKitRect(fromGlobal rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Clamps slight overflow. Rejects pixel coordinates, empty boxes and boxes too large to point at anything.
    static func usableBox(_ box: CGRect) -> CGRect? {
        let values = [box.origin.x, box.origin.y, box.size.width, box.size.height]
        guard values.allSatisfy(\.isFinite), box.size.width > 0, box.size.height > 0,
              values.allSatisfy({ (-0.05...1.05).contains($0) }) else { return nil }
        let clamped = box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !clamped.isEmpty, clamped.width * clamped.height <= 0.6 else { return nil }
        return clamped
    }

    static func rect(for box: CGRect, in frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX + box.minX * frame.width, y: frame.minY + box.minY * frame.height,
            width: box.width * frame.width, height: box.height * frame.height
        )
    }

    /// Follows a window that moved. A resized window has a new layout, so the location is unknown.
    static func rebased(_ rect: CGRect, from old: CGRect, to new: CGRect) -> CGRect? {
        guard abs(old.width - new.width) <= 2, abs(old.height - new.height) <= 2 else { return nil }
        return rect.offsetBy(dx: new.minX - old.minX, dy: new.minY - old.minY)
    }

    public static func pixelSize(points: CGSize, scale: CGFloat, maxEdge: CGFloat) -> CGSize {
        let pixels = CGSize(width: points.width * scale, height: points.height * scale)
        let factor = min(1, maxEdge / max(pixels.width, pixels.height, 1))
        return CGSize(width: max(1, (pixels.width * factor).rounded()), height: max(1, (pixels.height * factor).rounded()))
    }
}
