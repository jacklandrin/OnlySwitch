import SystemMonitor

/// Arranges the full-size panel tiles: CPU and Network take a whole row, the others share one in pairs.
struct SystemMonitorPanelLayout: Equatable {
    enum Row: Equatable, Identifiable, Sendable {
        case full(SystemMonitorMetric)
        case pair(SystemMonitorMetric, SystemMonitorMetric)

        var metrics: [SystemMonitorMetric] {
            switch self {
            case let .full(metric): [metric]
            case let .pair(first, second): [first, second]
            }
        }

        var id: String { metrics.map(\.rawValue).joined(separator: "+") }
    }

    let rows: [Row]

    /// Each narrow metric pairs with the next narrow one, at the first one's position.
    init(metrics: [SystemMonitorMetric]) {
        var rows: [Row] = []
        var waitingIndex: Int?
        for metric in metrics {
            if metric == .cpu || metric == .network {
                rows.append(.full(metric))
            } else if let index = waitingIndex {
                rows[index] = .pair(rows[index].metrics[0], metric)
                waitingIndex = nil
            } else {
                waitingIndex = rows.count
                rows.append(.full(metric))
            }
        }
        self.rows = rows
    }
}
