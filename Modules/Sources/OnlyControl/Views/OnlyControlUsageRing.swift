import SwiftUI

/// Capacity ring that shrinks to the space it is given, with the value in the middle.
/// `Gauge(.accessoryCircularCapacity)` has a fixed minimum size and overflows small grid cells.
public struct OnlyControlUsageRing: View {
    let fraction: Double?
    let valueText: String
    let tint: Color

    public init(fraction: Double?, valueText: String, tint: Color) {
        self.fraction = fraction
        self.valueText = valueText
        self.tint = tint
    }

    public var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: 5)
            Circle()
                .trim(from: 0, to: min(max(fraction ?? 0, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(valueText)
                .font(.system(.title2, design: .rounded).bold().monospacedDigit())
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .padding(8)
        }
        .padding(2.5)
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth, value: fraction)
    }
}
