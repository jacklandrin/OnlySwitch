import SwiftUI
import SystemMonitor

struct SystemMonitorCPUCoreGroupView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let group: SystemMonitorCPUCoreGroup
    let accent: Color
    /// Side by side, a header keeps its width and takes it from the other group's free space.
    var keepsHeaderOnOneLine = false

    private static let barHeight: CGFloat = 17

    var body: some View {
        let average = SystemMonitorFormatter.percentage(group.averageUsage ?? 0)

        VStack(alignment: .leading, spacing: 3) {
            header(average: average)
            HStack(spacing: 2) {
                ForEach(Array(group.usages.enumerated()), id: \.offset) { _, usage in
                    bar(usage)
                }
            }
            .accessibilityHidden(true)
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Text(verbatim: "\(average), \("Cores".localized()): \(group.usages.count)"))
    }

    private var title: String {
        switch group.kind {
        case .superCore: "Super Cores".localized()
        case .performance: "Performance Cores".localized()
        case .efficiency: "Efficiency Cores".localized()
        case .unknown: "Cores".localized()
        }
    }

    private var tint: Color {
        switch group.kind {
        case .superCore: .purple
        case .performance, .unknown: accent
        case .efficiency: .green
        }
    }

    private func header(average: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(title)
                .lineLimit(keepsHeaderOnOneLine ? 1 : 2)
                .fixedSize(horizontal: keepsHeaderOnOneLine, vertical: true)
            Text(group.usages.count, format: .number)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            SystemMonitorReservedText(text: average, widest: SystemMonitorFormatter.percentage(1))
                .foregroundStyle(.secondary)
        }
    }

    private func bar(_ usage: Double) -> some View {
        let fraction = usage.isFinite ? min(max(usage, 0), 1) : 0
        return RoundedRectangle(cornerRadius: 2)
            .fill(Color.primary.opacity(0.1))
            // A small ideal width lets the header alone decide whether groups fit side by side.
            .frame(minWidth: 1, idealWidth: 4, maxWidth: 9)
            .frame(height: Self.barHeight)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(tint)
                    .frame(height: Self.barHeight * fraction)
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: fraction)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 10) {
        SystemMonitorCPUCoreGroupView(
            group: .init(kind: .performance, usages: (0 ..< 12).map { Double($0) / 11 }),
            accent: .accentColor
        )
        SystemMonitorCPUCoreGroupView(
            group: .init(kind: .efficiency, usages: [0.8, 0.6, 0.4, 0.2]),
            accent: .accentColor
        )
    }
    .padding()
    .frame(width: 300)
}
