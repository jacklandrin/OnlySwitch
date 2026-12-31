import RemoteCore
import SwiftUI

struct RemoteSystemMonitorCPUCoresView: View {
    let presentation: RemoteSystemMonitorCPUCoresPresentation

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let barHeight: CGFloat = 18

    var body: some View {
        // Side by side when every header fits, otherwise one below the other.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(presentation.groups) { group in
                    groupView(group, keepsHeaderOnOneLine: true)
                }
            }
            VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
                ForEach(presentation.groups) { group in
                    groupView(group, keepsHeaderOnOneLine: false)
                }
            }
        }
        .font(.caption)
    }

    private func groupView(
        _ group: RemoteSystemMonitorCPUCoresPresentation.Group,
        keepsHeaderOnOneLine: Bool
    ) -> some View {
        let average = RemoteSystemMonitorFormat.percentage(group.average)
        let coresLabel = String(localized: "Cores")

        return VStack(alignment: .leading, spacing: 4) {
            header(group, average: average, keepsOneLine: keepsHeaderOnOneLine)
            HStack(spacing: 2) {
                ForEach(Array(group.fractions.enumerated()), id: \.offset) { _, fraction in
                    bar(fraction, tint: tint(group.kind))
                }
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title(group.kind)))
        .accessibilityValue(Text(verbatim: "\(average), \(coresLabel): \(group.fractions.count)"))
    }

    /// Below the other groups, a long title gets its own line before it breaks around the numbers.
    @ViewBuilder
    private func header(
        _ group: RemoteSystemMonitorCPUCoresPresentation.Group,
        average: String,
        keepsOneLine: Bool
    ) -> some View {
        let name = Text(title(group.kind))
        let count = Text(group.fractions.count, format: .number).foregroundStyle(.secondary)
        let usage = RemoteSystemMonitorReservedText(text: average, widest: RemoteSystemMonitorFormat.percentage(1))
            .foregroundStyle(.secondary)
        let oneLine = HStack(alignment: .firstTextBaseline, spacing: 3) {
            name.fixedSize()
            count.fixedSize()
            Spacer(minLength: 0)
            usage
        }

        if keepsOneLine {
            oneLine
        } else {
            ViewThatFits(in: .horizontal) {
                oneLine
                VStack(alignment: .leading, spacing: 1) {
                    name
                    HStack(alignment: .firstTextBaseline) {
                        count
                        Spacer(minLength: 6)
                        usage
                    }
                }
            }
        }
    }

    private func bar(_ fraction: Double, tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color.primary.opacity(0.1))
            // A small ideal width lets the header alone decide whether groups fit side by side.
            .frame(minWidth: 1, idealWidth: 4, maxWidth: 10)
            .frame(height: Self.barHeight)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(tint)
                    .frame(height: Self.barHeight * fraction)
            }
            .clipShape(.rect(cornerRadius: 2))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: fraction)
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
