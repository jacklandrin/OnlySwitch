import RemoteCore
import SwiftUI

struct RemoteSystemMonitorGPURowsView: View {
    let presentation: RemoteSystemMonitorGPUPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(presentation.usageRows) { row in
                RemoteSystemMonitorValueRow(
                    title: title(row.kind),
                    value: RemoteSystemMonitorFormat.percentage(row.fraction),
                    widest: RemoteSystemMonitorFormat.widestPercentage
                )
            }
            if let bytes = presentation.memoryInUseBytes {
                RemoteSystemMonitorValueRow(
                    title: "GPU Memory",
                    value: RemoteSystemMonitorFormat.memory(bytes),
                    widest: RemoteSystemMonitorFormat.widestGPUMemory
                )
            }
        }
    }

    private func title(_ kind: RemoteSystemMonitorGPUPresentation.Row.Kind) -> LocalizedStringKey {
        switch kind {
        case .renderer: "Renderer"
        case .tiler: "Tiler"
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
