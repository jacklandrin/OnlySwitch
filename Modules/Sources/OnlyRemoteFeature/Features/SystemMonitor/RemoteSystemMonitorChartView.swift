import SwiftUI

/// A small history graph. It does not animate: readings change every second.
struct RemoteSystemMonitorChartView: View {
    enum Scale {
        /// Fractions from 0 to 1.
        case unit
        /// Scaled to the largest sample.
        case adaptive
    }

    let values: [Double]
    let title: LocalizedStringKey
    let tint: Color
    var height: CGFloat = RemoteSystemMonitorTileMetrics.sparklineHeight
    var scale: Scale = .unit
    let accessibilityValue: String

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: accessibilityValue))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard values.isEmpty == false else { return }
        let maximum = scale == .unit ? 1 : max(values.max() ?? 0, 1)
        let markerRadius: CGFloat = 2.5
        let width = max(size.width - markerRadius - 1, 1)
        let step = width / CGFloat(max(values.count - 1, 1))
        let baseline = max(size.height - markerRadius - 1, markerRadius)
        let plotHeight = max(baseline - markerRadius - 1, 1)

        for fraction in [0.0, 0.5, 1.0] {
            var grid = Path()
            let y = baseline - plotHeight * fraction
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: width, y: y))
            context.stroke(grid, with: .color(.primary.opacity(0.08)), lineWidth: 0.5)
        }

        let points = values.enumerated().map { index, value in
            let fraction = value.isFinite ? min(max(value / maximum, 0), 1) : 0
            return CGPoint(x: CGFloat(index) * step, y: baseline - plotHeight * fraction)
        }
        var line = Path()
        line.addLines(points)
        var area = line
        area.addLine(to: CGPoint(x: points.last?.x ?? 0, y: baseline))
        area.addLine(to: CGPoint(x: 0, y: baseline))
        area.closeSubpath()
        context.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [tint.opacity(0.32), tint.opacity(0.02)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: baseline)
            )
        )
        context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))

        if let last = points.last {
            let marker = CGRect(
                x: last.x - markerRadius,
                y: last.y - markerRadius,
                width: markerRadius * 2,
                height: markerRadius * 2
            )
            context.fill(Path(ellipseIn: marker), with: .color(tint))
        }
    }
}
