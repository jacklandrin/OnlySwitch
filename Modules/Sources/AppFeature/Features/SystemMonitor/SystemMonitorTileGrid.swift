import ComposableArchitecture
import SwiftUI
import SystemMonitor

/// The full-size panel: one tile per metric, placed by `SystemMonitorPanelLayout`.
struct SystemMonitorTileGrid: View {
    let layout: SystemMonitorPanelLayout
    let snapshot: SystemMonitorSnapshot
    let store: StoreOf<SystemMonitorReducer>

    var body: some View {
        ForEach(layout.rows) { row in
            switch row {
            case let .full(metric):
                tile(metric, isPaired: false)
            case let .pair(first, second):
                HStack(alignment: .top, spacing: SystemMonitorTileMetrics.spacing) {
                    tile(first, isPaired: true)
                    tile(second, isPaired: true)
                }
                // Both tiles take the height of the taller one.
                .fixedSize(horizontal: false, vertical: true)

                // A process list is too wide for half a row.
                if row.metrics.contains(.memory), store.expandedMetrics.contains(.memory),
                   snapshot.memory.value != nil {
                    SystemMonitorMemoryProcessesTile(processes: snapshot.topMemoryProcesses, store: store)
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ metric: SystemMonitorMetric, isPaired: Bool) -> some View {
        switch metric {
        case .cpu:
            SystemMonitorCPUTile(snapshot: snapshot, store: store)
        case .gpu:
            SystemMonitorGPUTile(snapshot: snapshot, history: store.history)
        case .memory:
            SystemMonitorMemoryTile(snapshot: snapshot, showsProcessesInside: isPaired == false, store: store)
        case .disk:
            SystemMonitorDiskTile(disks: snapshot.disks)
        case .network:
            SystemMonitorNetworkTile(snapshot: snapshot, store: store)
        case .battery:
            SystemMonitorBatteryTile(battery: snapshot.battery?.value)
        }
    }
}
