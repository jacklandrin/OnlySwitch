import Extensions
import OnlyControl
import SwiftUI

/// Left, right and case battery as compact rings. Components that are unavailable are not passed in.
struct AirPodsBatteryGaugeView: View {
    let levels: [OnlyControlAirPodsBattery.Level]

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "airpods")
                .font(.body)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            ForEach(levels) { level in
                AirPodsBatteryRing(fraction: level.fraction, title: Self.title(level.component))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onlyControlModuleBackground()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("AirPods battery levels".localized())
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        levels
            .map { "\(Self.title($0.component)) \($0.fraction.formatted(.percent.precision(.fractionLength(0))))" }
            .joined(separator: ", ")
    }

    private static func title(_ component: OnlyControlAirPodsBattery.Component) -> String {
        switch component {
        case .left: "Left".localized()
        case .right: "Right".localized()
        case .case: "Case".localized()
        }
    }
}

/// A 30 pt capacity ring with the percentage inside and the component name below.
/// `Gauge(.accessoryCircularCapacity)` has a fixed intrinsic size that ignores `.frame`, so the ring is drawn here.
private struct AirPodsBatteryRing: View {
    let fraction: Double
    let title: String

    private var tint: Color { fraction < 0.2 ? .red : .green }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().stroke(tint.opacity(0.25), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: min(max(fraction, 0), 1))
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(fraction, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 8, weight: .semibold).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(3)
            }
            .frame(width: 30, height: 30)
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
