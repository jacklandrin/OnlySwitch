import AppKit

/// Draws all segments into one template image, so AppKit handles the menu bar's appearance.
enum SystemMonitorStatusItemImage {
    /// Baselines are measured from the bottom of a bar of this height.
    private static let referenceHeight: CGFloat = 22

    private static var labelFont: NSFont { .systemFont(ofSize: 8, weight: .semibold) }
    private static var valueFont: NSFont { .monospacedDigitSystemFont(ofSize: 10, weight: .medium) }
    private static var rateFont: NSFont { .monospacedDigitSystemFont(ofSize: 9, weight: .medium) }

    private enum Alignment {
        case left
        case center
        case right
    }

    static func make(for presentation: SystemMonitorStatusItemPresentation, height: CGFloat) -> NSImage {
        let size = NSSize(width: presentation.width, height: height)
        let image = NSImage(size: size, flipped: false) { bounds in
            draw(presentation, in: bounds)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func draw(_ presentation: SystemMonitorStatusItemPresentation, in bounds: NSRect) {
        let bottom = bounds.minY + (bounds.height - referenceHeight) / 2
        var x = bounds.minX

        for segment in presentation.segments {
            let width = segment.width
            switch segment.content {
            case let .value(label, value):
                draw(label, font: labelFont, .center, x: x, width: width, baseline: bottom + 13)
                draw(value, font: valueFont, .center, x: x, width: width, baseline: bottom + 3)

            case let .network(upload, download):
                let rows = [("↑", upload, bottom + 12.5), ("↓", download, bottom + 3)]
                for (arrow, rate, baseline) in rows {
                    draw(arrow, font: rateFont, .left, x: x, width: width, baseline: baseline)
                    draw(rate, font: rateFont, .right, x: x, width: width, baseline: baseline)
                }
            }
            x += width + SystemMonitorStatusItemPresentation.segmentSpacing
        }
    }

    private static func draw(
        _ string: String,
        font: NSFont,
        _ alignment: Alignment,
        x: CGFloat,
        width: CGFloat,
        baseline: CGFloat
    ) {
        let text = NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: NSColor.black,
        ])
        let slack = width - text.size().width
        let offset: CGFloat = switch alignment {
        case .left: 0
        case .center: slack / 2
        case .right: slack
        }
        // Without `usesLineFragmentOrigin`, the rectangle's origin is the baseline.
        text.draw(
            with: NSRect(origin: pixelAligned(NSPoint(x: x + offset, y: baseline)), size: .zero),
            options: []
        )
    }

    private static func pixelAligned(_ point: NSPoint) -> NSPoint {
        guard let context = NSGraphicsContext.current?.cgContext else { return point }
        let device = context.convertToDeviceSpace(point)
        return context.convertToUserSpace(CGPoint(x: device.x.rounded(), y: device.y.rounded()))
    }
}
