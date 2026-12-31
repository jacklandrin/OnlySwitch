import ComposableArchitecture
import RemoteCore
import SwiftUI

/// One tile per metric, placed by `RemoteSystemMonitorTileLayout`.
struct RemoteSystemMonitorTileGrid: View {
    let layout: RemoteSystemMonitorTileLayout
    let snapshot: SystemMonitorSnapshot
    let store: StoreOf<RemoteSystemMonitorFeature>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: RemoteSystemMonitorTileMetrics.spacing) {
            ForEach(layout.rows) { row in
                rowView(row)
                // A process list is too wide for part of a row.
                if row.metrics.count > 1, row.metrics.contains(.memory), store.expandedMetrics.contains(.memory),
                   let memory = snapshot.memory.value {
                    RemoteSystemMonitorMemoryDetailsTile(memory: memory, processes: snapshot.topMemoryProcesses)
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: store.expandedMetrics)
    }

    @ViewBuilder
    private func rowView(_ row: RemoteSystemMonitorTileLayout.Row) -> some View {
        if row.metrics.count == 1, let metric = row.metrics.first {
            tile(metric, isAlone: true)
        } else {
            // Tiles take the height of the tallest, except beside an open CPU or Network tile.
            let usesNaturalHeights = row.metrics.contains {
                ($0 == .cpu || $0 == .network) && store.expandedMetrics.contains($0)
            }
            HStack(alignment: .top, spacing: RemoteSystemMonitorTileMetrics.spacing) {
                ForEach(row.metrics, id: \.self) { metric in
                    tile(metric, isAlone: false)
                        .fixedSize(horizontal: false, vertical: usesNaturalHeights)
                }
            }
            .fixedSize(horizontal: false, vertical: usesNaturalHeights == false)
        }
    }

    @ViewBuilder
    private func tile(_ metric: SystemMonitorMetric, isAlone: Bool) -> some View {
        switch metric {
        case .cpu:
            RemoteSystemMonitorCPUTile(
                snapshot: snapshot,
                history: store.history,
                isExpanded: store.expandedMetrics.contains(.cpu)
            ) {
                store.send(.toggleExpandedMetric(.cpu))
            }
        case .gpu:
            RemoteSystemMonitorGPUTile(snapshot: snapshot, history: store.history)
        case .memory:
            RemoteSystemMonitorMemoryTile(
                snapshot: snapshot,
                history: store.history,
                isExpanded: store.expandedMetrics.contains(.memory),
                showsDetailsInside: isAlone
            ) {
                store.send(.toggleExpandedMetric(.memory))
            }
        case .disk:
            RemoteSystemMonitorDiskTile(disks: snapshot.disks)
        case .network:
            RemoteSystemMonitorNetworkTile(
                snapshot: snapshot,
                history: store.history,
                isExpanded: store.expandedMetrics.contains(.network)
            ) {
                store.send(.toggleExpandedMetric(.network))
            }
        case .battery:
            RemoteSystemMonitorBatteryTile(battery: snapshot.battery?.value)
        }
    }
}
