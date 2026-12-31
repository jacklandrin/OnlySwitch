import RemoteCore
import SwiftUI

struct RemoteSystemMonitorCPUCoresView: View {
    let presentation: RemoteSystemMonitorCPUCoresPresentation

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let barHeight: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(presentation.groups) { group in
                groupView(group)
            }
        }
        .font(.caption)
    }

    private func groupView(_ group: RemoteSystemMonitorCPUCoresPresentation.Group) -> some View {
        let average = Self.percentText(group.average)
        let coresLabel = String(localized: "Cores")

        return VStack(alignment: .leading, spacing: 5) {
            header(group, average: average)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 8, maximum: 10), spacing: 4)],
                alignment: .leading,
                spacing: 4
            ) {
                ForEach(Array(group.fractions.enumerated()), id: \.offset) { _, fraction in
                    bar(fraction, tint: tint(group.kind))
                }
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title(group.kind)))
        .accessibilityValue(Text(verbatim: "\(average), \(coresLabel): \(group.fractions.count)"))
    }

    /// Moves the average, then also the count, to a second line when the card is too narrow.
    private func header(_ group: RemoteSystemMonitorCPUCoresPresentation.Group, average: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                titleText(group)
                countText(group)
                Spacer(minLength: 6)
                averageText(average, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    titleText(group)
                    countText(group)
                }
                averageText(average, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                titleText(group)
                HStack(alignment: .firstTextBaseline) {
                    countText(group)
                    Spacer(minLength: 6)
                    averageText(average, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func titleText(_ group: RemoteSystemMonitorCPUCoresPresentation.Group) -> some View {
        Text(title(group.kind))
            .foregroundStyle(.secondary)
    }

    private func countText(_ group: RemoteSystemMonitorCPUCoresPresentation.Group) -> some View {
        Text(group.fractions.count, format: .number)
            .foregroundStyle(.secondary)
    }

    /// Room for "100%" is always reserved, so a changing value never moves the layout.
    private func averageText(_ average: String, alignment: Alignment) -> some View {
        Text(verbatim: Self.percentText(1))
            .hidden()
            .overlay(alignment: alignment) {
                Text(verbatim: average)
                    .fixedSize()
            }
            .monospacedDigit()
    }

    private func bar(_ fraction: Double, tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color.primary.opacity(0.1))
            .frame(height: Self.barHeight)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(tint)
                    .frame(height: Self.barHeight * fraction)
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: fraction)
    }

    private static func percentText(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    private func title(_ kind: SystemMonitorCPUCoreGroup.Kind) -> LocalizedStringKey {
        switch kind {
        case .superCore: "Super Cores"
        case .performance: "Performance Cores"
        case .efficiency: "Efficiency Cores"
        case .unknown: "Cores"
        }
    }

    private func tint(_ kind: SystemMonitorCPUCoreGroup.Kind) -> Color {
        switch kind {
        case .superCore: .purple
        case .performance, .unknown: .blue
        case .efficiency: .green
        }
    }
}

#Preview {
    if let presentation = RemoteSystemMonitorCPUCoresPresentation(groups: [
        .init(kind: .performance, usages: (0 ..< 12).map { Double($0) / 11 }),
        .init(kind: .efficiency, usages: [0.8, 0.6, 0.4, 0.2])
    ]) {
        RemoteSystemMonitorCPUCoresView(presentation: presentation)
            .padding()
    }
}
