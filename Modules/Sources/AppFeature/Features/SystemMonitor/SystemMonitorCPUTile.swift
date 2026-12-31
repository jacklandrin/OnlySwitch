import ComposableArchitecture
import SwiftUI
import SystemMonitor

struct SystemMonitorCPUTile: View {
    @Environment(\.colorScheme) private var colorScheme
    let snapshot: SystemMonitorSnapshot
    let store: StoreOf<SystemMonitorReducer>

    var body: some View {
        let title = "CPU".localized()
        let accent = Color.systemMonitorProcessor(colorScheme)
        let processor = SystemMonitorProcessorPresentation(snapshot.hardware.cpu, metricName: title)
        let groups = (snapshot.cpuCoreGroups ?? []).filter { $0.usages.isEmpty == false }
        let usage = snapshot.cpuUsage.value
        let temperature = snapshot.cpuTemperatureCelsius

        VStack(alignment: .leading, spacing: SystemMonitorTileMetrics.contentSpacing) {
            SystemMonitorTileHeader(
                title: title,
                symbolName: "cpu",
                tint: accent,
                subtitles: processor.subtitles,
                accessibilityValue: processor.accessibilityValue(usage: usage, temperature: temperature),
                details: processor.details(temperature: temperature)
            ) {
                SystemMonitorHeaderValues(temperature: temperature.value, usage: usage)
            }

            if usage != nil {
                SystemMonitorChartView(
                    points: store.history.snapshots.map { $0.cpuUsage.value ?? 0 },
                    tint: accent,
                    accessibilityLabel: "Usage history".localized(),
                    valueDescription: SystemMonitorFormatter.percentage,
                    height: SystemMonitorTileMetrics.sparklineHeight
                )
            } else {
                SystemMonitorUnavailableLine()
            }

            if groups.isEmpty {
                SystemMonitorUnavailableLine(text: processor.counts)
            } else {
                coreGroups(groups, accent: accent)
            }

            if usage != nil {
                let isExpanded = store.expandedMetrics.contains(.cpu)
                SystemMonitorDisclosureButton(title: "Top Processes".localized(), isExpanded: isExpanded) {
                    store.send(.toggleExpandedMetric(.cpu))
                }
                if isExpanded {
                    SystemMonitorProcessList(processes: snapshot.processes, metric: .cpu, store: store)
                }
            }
        }
        .systemMonitorTileSurface()
    }

    /// Side by side when every header fits, otherwise one below the other.
    private func coreGroups(_ groups: [SystemMonitorCPUCoreGroup], accent: Color) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    SystemMonitorCPUCoreGroupView(group: group, accent: accent, keepsHeaderOnOneLine: true)
                }
            }
            VStack(alignment: .leading, spacing: SystemMonitorTileMetrics.contentSpacing) {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    SystemMonitorCPUCoreGroupView(group: group, accent: accent)
                }
            }
        }
    }
}
