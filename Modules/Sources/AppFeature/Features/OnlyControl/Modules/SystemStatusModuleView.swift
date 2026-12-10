import Extensions
import OnlyControl
import RemoteCore
import SwiftUI
import SystemMonitor

/// One System Monitor metric. Sampling is started by the reducer, not this view.
struct SystemStatusModuleView: View {
    let metric: OnlyControlStatusMetric
    let size: OnlyControlModuleSize
    let entry: OnlyControlCatalogEntry
    let snapshot: SystemMonitorSnapshot?
    let onShowDetails: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var monitorMetric: SystemMonitorMetric {
        SystemMonitorMetric(rawValue: metric.rawValue) ?? .cpu
    }

    var body: some View {
        OnlyControlModuleSurface(title: entry.title) {
            if size == .small {
                smallContent
            } else {
                OnlyControlModuleHeader(entry: entry, onShowDetails: onShowDetails)
                if let snapshot {
                    SystemMonitorCompactMetricView(metric: monitorMetric, snapshot: snapshot)
                        .frame(maxHeight: .infinity)
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private var smallContent: some View {
        Button(action: onShowDetails) {
            VStack(spacing: 2) {
                if let snapshot {
                    if metric == .network, let network = snapshot.network.value {
                        networkSummary(network)
                    } else if let usage {
                        OnlyControlUsageRing(
                            fraction: usage,
                            valueText: Int((usage * 100).rounded()).formatted(),
                            tint: tint(for: usage)
                        )
                    } else {
                        Text("Unavailable".localized()).font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView().controlSize(.small).frame(maxHeight: .infinity)
                }
                Text(entry.title).font(.caption2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .help("Show Details".localized())
    }

    private func networkSummary(_ network: SystemMonitorNetwork) -> some View {
        VStack(spacing: 1) {
            Label(SystemMonitorFormatter.rate(bytesPerSecond: network.downloadBytesPerSecond), systemImage: "arrow.down")
            Label(SystemMonitorFormatter.rate(bytesPerSecond: network.uploadBytesPerSecond), systemImage: "arrow.up")
        }
        .font(.system(size: 9).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    /// Same per-metric colors as the System Monitor tab; turns red when the metric is nearly saturated.
    private func tint(for usage: Double) -> Color {
        if usage >= 0.9 { return .red }
        switch metric {
        case .cpu, .gpu: return colorScheme == .dark ? Color(red: 0.20, green: 0.68, blue: 1) : .accentColor
        case .memory: return .mint
        case .disk: return .orange
        case .network: return .blue
        }
    }

    private var usage: Double? {
        guard let snapshot else { return nil }
        let value: Double?
        switch metric {
        case .cpu: value = snapshot.cpuUsage.value
        case .gpu: value = snapshot.gpuUsage.value
        case .memory: value = snapshot.memory.value?.usage
        case .disk: value = snapshot.disks.first?.usage
        case .network: value = nil
        }
        return value.map { min(max($0, 0), 1) }
    }
}
