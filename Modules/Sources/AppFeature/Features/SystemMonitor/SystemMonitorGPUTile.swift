import SwiftUI
import SystemMonitor

struct SystemMonitorGPUTile: View {
    @Environment(\.colorScheme) private var colorScheme
    let snapshot: SystemMonitorSnapshot
    let history: SystemMonitorHistory

    var body: some View {
        let title = "GPU".localized()
        let accent = Color.systemMonitorProcessor(colorScheme)
        let processor = SystemMonitorProcessorPresentation(snapshot.hardware.gpu, metricName: title)
        let usage = snapshot.gpuUsage.value
        let temperature = snapshot.gpuTemperatureCelsius

        VStack(alignment: .leading, spacing: SystemMonitorTileMetrics.contentSpacing) {
            SystemMonitorTileHeader(
                title: title,
                symbolName: "rectangle.3.group",
                tint: accent,
                subtitles: processor.subtitles,
                accessibilityValue: processor.accessibilityValue(usage: usage, temperature: temperature),
                details: processor.details(temperature: temperature)
            ) {
                SystemMonitorHeaderValues(temperature: temperature.value, usage: usage)
            }

            if usage != nil {
                SystemMonitorChartView(
                    points: history.snapshots.map { $0.gpuUsage.value ?? 0 },
                    tint: accent,
                    accessibilityLabel: "Usage history".localized(),
                    valueDescription: SystemMonitorFormatter.percentage,
                    height: SystemMonitorTileMetrics.sparklineHeight
                )
            } else {
                SystemMonitorUnavailableLine()
            }

            if let statistics = snapshot.gpuStatistics {
                statisticsRows(statistics)
            }
        }
        .systemMonitorTileSurface()
    }

    @ViewBuilder
    private func statisticsRows(_ statistics: SystemMonitorGPUStatistics) -> some View {
        if let usage = statistics.rendererUsage {
            SystemMonitorValueRow(
                title: "Renderer".localized(),
                value: SystemMonitorFormatter.percentage(usage),
                widest: SystemMonitorFormatter.percentage(1)
            )
        }
        if let usage = statistics.tilerUsage {
            SystemMonitorValueRow(
                title: "Tiler".localized(),
                value: SystemMonitorFormatter.percentage(usage),
                widest: SystemMonitorFormatter.percentage(1)
            )
        }
        if let bytes = statistics.memoryInUseBytes {
            SystemMonitorValueRow(
                title: "GPU Memory".localized(),
                value: SystemMonitorFormatter.bytes(bytes: Double(bytes)),
                widest: "1023 MB"
            )
        }
    }
}
