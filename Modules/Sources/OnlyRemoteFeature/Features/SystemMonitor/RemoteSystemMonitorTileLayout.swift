import RemoteCore
import SwiftUI

/// Places the visible metrics in rows, keeping the user's order.
struct RemoteSystemMonitorTileLayout: Equatable {
    enum Mode: Equatable { case single, regular, wide }

    struct Row: Equatable, Identifiable {
        let metrics: [SystemMonitorMetric]
        var id: String { metrics.map(\.rawValue).joined(separator: "-") }
    }

    let rows: [Row]

    init(metrics: [SystemMonitorMetric], mode: Mode) {
        switch mode {
        case .single:
            rows = metrics.map { Row(metrics: [$0]) }
        case .regular:
            let narrow = metrics.filter { Self.isLarge($0) == false }
            rows = Self.rows(metrics) { metric in
                guard Self.isLarge(metric) == false else { return [metric] }
                guard let index = narrow.firstIndex(of: metric), index.isMultiple(of: 2) else { return nil }
                return Array(narrow[index ..< min(index + 2, narrow.count)])
            }
        case .wide:
            let large = metrics.filter { Self.isLarge($0) }
            let narrow = metrics.filter { Self.isLarge($0) == false }
            rows = Self.rows(metrics) { metric in
                let group = Self.isLarge(metric) ? large : narrow
                return metric == group.first ? group : nil
            }
        }
    }

    static func mode(contentWidth: CGFloat, dynamicTypeSize: DynamicTypeSize) -> Mode {
        if dynamicTypeSize.isAccessibilitySize || contentWidth < 300 { return .single }
        return contentWidth >= 700 ? .wide : .regular
    }

    /// CPU and Network need more room than the other metrics.
    private static func isLarge(_ metric: SystemMonitorMetric) -> Bool {
        metric == .cpu || metric == .network
    }

    /// `row` returns the row that starts at a metric, or `nil` when an earlier row already holds it.
    private static func rows(
        _ metrics: [SystemMonitorMetric],
        row: (SystemMonitorMetric) -> [SystemMonitorMetric]?
    ) -> [Row] {
        metrics.compactMap { row($0).map(Row.init(metrics:)) }
    }
}
