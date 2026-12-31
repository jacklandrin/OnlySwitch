import Foundation
import RemoteCore
import SwiftUI

struct RemoteSystemMonitorGPURowsView: View {
    let presentation: RemoteSystemMonitorGPUPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(presentation.usageRows) { row in
                let value = row.fraction.formatted(.percent.precision(.fractionLength(0)))
                VStack(alignment: .leading, spacing: 5) {
                    valueLine(title(row.kind), value: value)
                    ProgressView(value: row.fraction)
                        .tint(.purple)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(title(row.kind)))
                .accessibilityValue(value)
            }
            if let bytes = presentation.memoryInUseBytes {
                let value = Self.memoryText(bytes)
                valueLine("GPU Memory", value: value)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("GPU Memory")
                    .accessibilityValue(value)
            }
        }
        .font(.caption)
    }

    /// 1024-based like the Mac panel, and "0" rather than "Zero".
    private static func memoryText(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }

    private func title(_ kind: RemoteSystemMonitorGPUPresentation.Row.Kind) -> LocalizedStringKey {
        switch kind {
        case .renderer: "Renderer"
        case .tiler: "Tiler"
        }
    }

    /// Stacks the value under its title when they don't fit side by side.
    private func valueLine(_ title: LocalizedStringKey, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text(verbatim: value)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.secondary)
                Text(verbatim: value)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#Preview {
    if let presentation = RemoteSystemMonitorGPUPresentation(
        statistics: .init(rendererUsage: 0.34, tilerUsage: 0.12, memoryInUseBytes: 6_442_450_944)
    ) {
        RemoteSystemMonitorGPURowsView(presentation: presentation)
            .padding()
    }
}
