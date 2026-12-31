import RemoteCore
import Testing
@testable import AppFeature

struct SystemMonitorPanelLayoutTests {
    typealias Row = SystemMonitorPanelLayout.Row

    struct Example: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let metrics: [SystemMonitorMetric]
        let rows: [Row]
    }

    private static let fullWidthMetrics: Set<SystemMonitorMetric> = [.cpu, .network]

    private static let examples = [
        Example(
            testDescription: "All metrics",
            metrics: [.cpu, .gpu, .memory, .disk, .network, .battery],
            rows: [.full(.cpu), .pair(.gpu, .memory), .pair(.disk, .battery), .full(.network)]
        ),
        Example(
            testDescription: "Without a battery the disk fills its own row",
            metrics: [.cpu, .gpu, .memory, .disk, .network],
            rows: [.full(.cpu), .pair(.gpu, .memory), .full(.disk), .full(.network)]
        ),
        Example(
            testDescription: "Single narrow metric",
            metrics: [.memory],
            rows: [.full(.memory)]
        ),
        Example(
            testDescription: "Only full-width metrics",
            metrics: [.cpu, .network],
            rows: [.full(.cpu), .full(.network)]
        ),
        Example(
            testDescription: "No metrics",
            metrics: [],
            rows: []
        ),
        Example(
            testDescription: "Pairing across network",
            metrics: [.disk, .network, .battery],
            rows: [.pair(.disk, .battery), .full(.network)]
        ),
        Example(
            testDescription: "Custom input order is kept",
            metrics: [.battery, .network, .gpu, .cpu, .memory],
            rows: [.pair(.battery, .gpu), .full(.network), .full(.cpu), .full(.memory)]
        )
    ]

    /// Every subset of the metrics, each in the order of `allCases`.
    private static let subsets = SystemMonitorMetric.allCases.reduce(into: [[SystemMonitorMetric]]([[]])) { subsets, metric in
        subsets += subsets.map { $0 + [metric] }
    }

    @Test(arguments: examples)
    func arrangesMetricsInRows(_ example: Example) {
        #expect(SystemMonitorPanelLayout(metrics: example.metrics).rows == example.rows)
    }

    @Test(arguments: subsets)
    func everySubsetKeepsTheLayoutRules(_ metrics: [SystemMonitorMetric]) {
        let rows = SystemMonitorPanelLayout(metrics: metrics).rows
        let placed = rows.flatMap(\.metrics)
        var paired: [SystemMonitorMetric] = []
        var narrowInFullRows: [SystemMonitorMetric] = []
        for row in rows {
            switch row {
            case let .full(metric):
                if Self.fullWidthMetrics.contains(metric) == false {
                    narrowInFullRows.append(metric)
                }
            case let .pair(first, second):
                paired += [first, second]
            }
        }

        #expect(placed.count == metrics.count, "No metric is dropped or repeated")
        #expect(Set(placed) == Set(metrics))
        #expect(Set(rows.map(\.id)).count == rows.count, "Row ids are unique")
        #expect(Self.fullWidthMetrics.isDisjoint(with: paired), "CPU and network are never paired")
        #expect(narrowInFullRows.count <= 1, "Only one narrow metric can be left over")
    }
}
