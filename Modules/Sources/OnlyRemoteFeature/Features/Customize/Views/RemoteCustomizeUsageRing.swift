import SwiftUI

/// Capacity ring that shrinks to its cell, with the value in the middle. A remote copy of
/// `OnlyControlUsageRing` (`OnlyControl` is macOS-only); `Gauge` has a fixed minimum size.
struct RemoteCustomizeUsageRing: View {
    let fraction: Double?
    let valueText: String
    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var lineWidth = 5.0

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction ?? 0, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(verbatim: valueText)
                .font(.system(.title2, design: .rounded).bold().monospacedDigit())
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .padding(lineWidth + 3)
        }
        .padding(lineWidth / 2)
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .smooth, value: fraction)
        // The module reads the value as a whole.
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack {
        RemoteCustomizeUsageRing(fraction: 0.42, valueText: "42", tint: .accentColor)
        RemoteCustomizeUsageRing(fraction: 0.95, valueText: "95", tint: .red)
    }
    .frame(width: 180, height: 80)
    .padding()
}
