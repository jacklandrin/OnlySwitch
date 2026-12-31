import ComposableArchitecture
import SwiftUI
import SystemMonitor

struct SystemMonitorMemoryTile: View {
    let snapshot: SystemMonitorSnapshot
    /// A paired tile leaves the process list to `SystemMonitorMemoryProcessesTile`.
    let showsProcessesInside: Bool
    let store: StoreOf<SystemMonitorReducer>

    var body: some View {
        let title = "Memory".localized()
        let memory = snapshot.memory.value

        VStack(alignment: .leading, spacing: SystemMonitorTileMetrics.contentSpacing) {
            SystemMonitorTileHeader(
                title: title,
                symbolName: "memorychip",
                tint: .mint,
                accessibilityValue: memory.map { SystemMonitorFormatter.percentage($0.usage) }
                    ?? "Unavailable".localized()
            ) {
                SystemMonitorHeaderValues(usage: memory?.usage)
            }

            if let memory {
                SystemMonitorChartView(
                    points: store.history.snapshots.map { $0.memory.value?.usage ?? 0 },
                    tint: .mint,
                    accessibilityLabel: "Memory usage history".localized(),
                    valueDescription: SystemMonitorFormatter.percentage,
                    height: SystemMonitorTileMetrics.sparklineHeight
                )
                Text("%@ / %@".localizedFormat(
                    SystemMonitorFormatter.bytes(bytes: Double(memory.usedBytes)),
                    SystemMonitorFormatter.bytes(bytes: Double(memory.totalBytes))
                ))
                .font(.caption)
                .monospacedDigit()
                pressureLabel(memory.pressure)

                let isExpanded = store.expandedMetrics.contains(.memory)
                SystemMonitorDisclosureButton(title: "Top Processes".localized(), isExpanded: isExpanded) {
                    store.send(.toggleExpandedMetric(.memory))
                }
                if isExpanded, showsProcessesInside {
                    SystemMonitorProcessList(processes: snapshot.topMemoryProcesses, metric: .memory, store: store)
                }
            } else {
                SystemMonitorUnavailableLine()
            }
        }
        .systemMonitorTileSurface()
    }

    private func pressureLabel(_ pressure: MetricAvailability<SystemMonitorMemoryPressure>) -> some View {
        let tint: Color? = switch pressure.value {
        case .warning: .orange
        case .critical: .red
        case .normal, nil: nil
        }
        let description = SystemMonitorMemoryPressurePresentation.description(pressure)
        let symbol = Text(Image(systemName: symbolName(pressure))).foregroundStyle(tint ?? .secondary)
        // The symbol runs inline, so a long word keeps the tile's whole width.
        return Text("\(symbol) \(description)")
            .font(.caption)
            .foregroundStyle(tint == nil ? .secondary : .primary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, tint == nil ? 0 : 5)
            .padding(.vertical, tint == nil ? 0 : 2)
            .background((tint ?? .clear).opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
            .accessibilityLabel(Text(description))
    }

    private func symbolName(_ pressure: MetricAvailability<SystemMonitorMemoryPressure>) -> String {
        switch pressure {
        case .available(.normal): "checkmark.circle"
        case .available(.warning): "exclamationmark.triangle"
        case .available(.critical): "exclamationmark.octagon"
        case .unavailable: "questionmark.circle"
        }
    }
}

/// The memory processes across the panel, below the row that holds the memory tile.
struct SystemMonitorMemoryProcessesTile: View {
    let processes: [SystemMonitorProcess]
    let store: StoreOf<SystemMonitorReducer>

    var body: some View {
        VStack(alignment: .leading, spacing: SystemMonitorTileMetrics.contentSpacing) {
            Text(verbatim: "\("Memory".localized()) · \("Top Processes".localized())")
                .font(.caption.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            SystemMonitorProcessList(processes: processes, metric: .memory, store: store)
        }
        .systemMonitorTileSurface()
    }
}
