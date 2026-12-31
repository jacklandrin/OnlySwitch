import CoreGraphics
import RemoteCore
import SwiftUI
import Testing
@testable import OnlyRemoteFeature

struct RemoteSystemMonitorTileLayoutTests {
    typealias Mode = RemoteSystemMonitorTileLayout.Mode

    struct Example: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let metrics: [SystemMonitorMetric]
        let rows: [[SystemMonitorMetric]]
    }

    private static let regularExamples = [
        Example(
            testDescription: "Default order pairs disk with battery across network",
            metrics: [.cpu, .gpu, .memory, .disk, .network, .battery],
            rows: [[.cpu], [.gpu, .memory], [.disk, .battery], [.network]]
        ),
        Example(
            testDescription: "A leftover narrow metric is full width",
            metrics: [.cpu, .gpu, .memory, .disk, .network],
            rows: [[.cpu], [.gpu, .memory], [.disk], [.network]]
        ),
        Example(
            testDescription: "Hidden metrics leave no gap",
            metrics: [.gpu, .disk, .network],
            rows: [[.gpu, .disk], [.network]]
        ),
        Example(
            testDescription: "Custom order is kept",
            metrics: [.battery, .network, .gpu, .cpu, .memory],
            rows: [[.battery, .gpu], [.network], [.cpu], [.memory]]
        ),
        Example(testDescription: "Only full-width metrics", metrics: [.network, .cpu], rows: [[.network], [.cpu]]),
        Example(testDescription: "Single narrow metric", metrics: [.memory], rows: [[.memory]]),
        Example(testDescription: "Single full-width metric", metrics: [.cpu], rows: [[.cpu]]),
        Example(testDescription: "No metrics", metrics: [], rows: []),
    ]

    private static let wideExamples = [
        Example(
            testDescription: "Default order with four narrow metrics",
            metrics: [.cpu, .gpu, .memory, .disk, .network, .battery],
            rows: [[.cpu, .network], [.gpu, .memory, .disk, .battery]]
        ),
        Example(
            testDescription: "Three narrow metrics",
            metrics: [.cpu, .gpu, .memory, .disk, .network],
            rows: [[.cpu, .network], [.gpu, .memory, .disk]]
        ),
        Example(
            testDescription: "Two narrow metrics",
            metrics: [.cpu, .memory, .network, .battery],
            rows: [[.cpu, .network], [.memory, .battery]]
        ),
        Example(
            testDescription: "One narrow metric",
            metrics: [.cpu, .disk, .network],
            rows: [[.cpu, .network], [.disk]]
        ),
        Example(
            testDescription: "CPU without network is full width",
            metrics: [.gpu, .cpu, .memory],
            rows: [[.gpu, .memory], [.cpu]]
        ),
        Example(
            testDescription: "Network without CPU is full width",
            metrics: [.network, .gpu, .memory],
            rows: [[.network], [.gpu, .memory]]
        ),
        Example(
            testDescription: "Custom order is kept in and between rows",
            metrics: [.battery, .network, .gpu, .cpu, .memory],
            rows: [[.battery, .gpu, .memory], [.network, .cpu]]
        ),
        Example(testDescription: "Single metric", metrics: [.memory], rows: [[.memory]]),
        Example(testDescription: "No metrics", metrics: [], rows: []),
    ]

    /// Every subset of the metrics, each in the order of `allCases`.
    private static let subsets = SystemMonitorMetric.allCases.reduce(into: [[SystemMonitorMetric]]([[]])) { subsets, metric in
        subsets += subsets.map { $0 + [metric] }
    }

    private func rows(_ metrics: [SystemMonitorMetric], _ mode: Mode) -> [[SystemMonitorMetric]] {
        RemoteSystemMonitorTileLayout(metrics: metrics, mode: mode).rows.map(\.metrics)
    }

    @Test(arguments: regularExamples)
    func regularModePairsNarrowMetrics(_ example: Example) {
        #expect(rows(example.metrics, .regular) == example.rows)
    }

    @Test(arguments: wideExamples)
    func wideModeCollectsMetricsInTwoRows(_ example: Example) {
        #expect(rows(example.metrics, .wide) == example.rows)
    }

    @Test(arguments: [
        SystemMonitorMetric.allCases,
        [.battery, .network, .gpu, .cpu, .memory],
        [.memory],
        [],
    ] as [[SystemMonitorMetric]])
    func singleModeGivesEachMetricItsOwnRowInOrder(_ metrics: [SystemMonitorMetric]) {
        #expect(rows(metrics, .single) == metrics.map { [$0] })
    }

    @Test(arguments: [Mode.single, .regular, .wide], subsets)
    func everyMetricAppearsExactlyOnce(mode: Mode, metrics: [SystemMonitorMetric]) {
        for input in [metrics, Array(metrics.reversed())] {
            let layout = RemoteSystemMonitorTileLayout(metrics: input, mode: mode)
            let placed = layout.rows.flatMap(\.metrics)

            #expect(placed.count == input.count, "No metric is dropped or repeated")
            #expect(Set(placed) == Set(input))
            #expect(layout.rows.allSatisfy { $0.metrics.isEmpty == false }, "No row is empty")
            #expect(Set(layout.rows.map(\.id)).count == layout.rows.count, "Row ids are unique")
        }
    }

    @Test(arguments: [
        (0, .single),
        (299, .single),
        (300, .regular),
        (699, .regular),
        (700, .wide),
        (1_334, .wide),
    ] as [(CGFloat, Mode)])
    func modeFollowsTheContentWidth(width: CGFloat, expected: Mode) {
        #expect(RemoteSystemMonitorTileLayout.mode(contentWidth: width, dynamicTypeSize: .large) == expected)
        #expect(
            RemoteSystemMonitorTileLayout.mode(contentWidth: width, dynamicTypeSize: .xxxLarge) == expected,
            "The largest standard text size does not change the mode"
        )
    }

    @Test(arguments: [299, 300, 700, 1_334] as [CGFloat], [
        .accessibility1, .accessibility3, .accessibility5,
    ] as [DynamicTypeSize])
    func accessibilityTextSizesUseASingleColumn(width: CGFloat, dynamicTypeSize: DynamicTypeSize) {
        #expect(RemoteSystemMonitorTileLayout.mode(contentWidth: width, dynamicTypeSize: dynamicTypeSize) == .single)
    }
}
