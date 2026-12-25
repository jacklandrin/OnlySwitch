import Foundation

/// Rules shared by every surface that shows a metric.
public extension SystemMonitorSnapshot {
    /// Battery exists only where the Mac reported one. Other metrics are always offered.
    func offers(_ metric: SystemMonitorMetric) -> Bool {
        metric != .battery || battery != nil
    }

    /// 0...1 for metrics with one percentage; `nil` for Network and unavailable readings.
    func fraction(of metric: SystemMonitorMetric) -> Double? {
        let value: Double? = switch metric {
        case .cpu: cpuUsage.value
        case .gpu: gpuUsage.value
        case .memory: memory.value?.usage
        case .disk: disks.first?.usage
        case .battery: battery?.value?.charge
        case .network: nil
        }
        return value.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
    }

    /// Nearly saturated, or for the battery nearly empty and not on power.
    func isCritical(_ metric: SystemMonitorMetric) -> Bool {
        if metric == .battery { return battery?.value?.isLow ?? false }
        return (fraction(of: metric) ?? 0) >= 0.9
    }
}

public extension SystemMonitorPreferences {
    /// The panel's metrics in display order.
    func panelMetrics(for snapshot: SystemMonitorSnapshot) -> [SystemMonitorMetric] {
        SystemMonitorMetric.allCases.filter { enabledPanelMetrics.contains($0) && snapshot.offers($0) }
    }
}
