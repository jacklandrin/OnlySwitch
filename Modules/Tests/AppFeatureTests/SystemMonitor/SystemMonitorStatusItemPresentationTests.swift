import AppKit
import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

private let allMetrics = Set(SystemMonitorMetric.allCases)
private let kilobyte = 1_024.0
private let megabyte = 1_024 * kilobyte
private let gigabyte = 1_024 * megabyte

@MainActor
struct SystemMonitorStatusItemPresentationTests {
    @Test
    func segmentsFollowTheCanonicalMetricOrder() {
        let all = SystemMonitorStatusItemController.presentation(metrics: allMetrics, snapshot: nil)
        let some = SystemMonitorStatusItemController.presentation(metrics: [.network, .cpu], snapshot: nil)

        #expect(all.segments.map(\.metric) == SystemMonitorMetric.allCases)
        #expect(some.segments.map(\.metric) == [.cpu, .network])
    }

    @Test
    func missingReadingsShowDashes() {
        let presentation = SystemMonitorStatusItemController.presentation(metrics: allMetrics, snapshot: nil)

        #expect(presentation.segments.map(\.content) == [
            .value(label: "CPU", value: "—"),
            .value(label: "GPU", value: "—"),
            .value(label: "MEM", value: "—"),
            .value(label: "SSD", value: "—"),
            .network(upload: "—", download: "—"),
            .value(label: "BAT", value: "—"),
        ])
    }

    @Test
    func sixMetricsAre212PointsWide() {
        let presentation = SystemMonitorStatusItemController.presentation(metrics: allMetrics, snapshot: nil)

        #expect(presentation.width == 212)
    }

    @Test(arguments: SystemMonitorMetric.allCases)
    func widthDoesNotDependOnTheReading(metric: SystemMonitorMetric) {
        let expected: CGFloat = metric == .network ? 42 : 30
        let snapshots: [SystemMonitorSnapshot?] = [nil, Self.snapshot(usage: 0, rate: 0), Self.snapshot(usage: 1, rate: 5_000 * gigabyte)]

        for snapshot in snapshots {
            let presentation = SystemMonitorStatusItemController.presentation(metrics: [metric], snapshot: snapshot)
            #expect(presentation.width == expected)
        }
    }

    @Test(arguments: [
        (0, "0K"),
        (1_023, "1K"),
        (999.4 * kilobyte, "999K"),
        (999.6 * kilobyte, "1.0M"),
        (1_023.6 * kilobyte, "1.0M"),
        (9.94 * megabyte, "9.9M"),
        (9.96 * megabyte, "10M"),
        (999.4 * megabyte, "999M"),
        (1_023.6 * megabyte, "1.0G"),
        (9.96 * gigabyte, "10G"),
        (5_000 * gigabyte, "999G"),
        (.infinity, "0K"),
        (.nan, "0K"),
        (-1, "0K"),
        (-5 * megabyte, "0K"),
    ] as [(Double, String)])
    func compactRateChoosesTheUnitAfterRounding(bytesPerSecond: Double, expected: String) {
        #expect(SystemMonitorStatusItemFormatter.compactRate(bytesPerSecond: bytesPerSecond) == expected)
    }

    @Test(arguments: [0, 0.08, 0.88, 1])
    func percentagesAndLabelsFitTheirSegment(usage: Double) {
        let presentation = SystemMonitorStatusItemController.presentation(
            metrics: allMetrics,
            snapshot: Self.snapshot(usage: usage, rate: 0)
        )
        let labelFont = NSFont.systemFont(ofSize: 8, weight: .semibold)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)

        for segment in presentation.segments {
            guard case let .value(label, value) = segment.content else { continue }
            #expect(Self.width(of: label, font: labelFont) <= segment.width, "\(label)")
            #expect(Self.width(of: value, font: valueFont) <= segment.width, "\(label) \(value)")
        }
    }

    @Test(arguments: [
        0, 888 * kilobyte, 8.8 * megabyte, 888 * megabyte, 8.8 * gigabyte, 888 * gigabyte, 5_000 * gigabyte,
    ])
    func networkRatesFitTheirSegmentBesideTheArrow(rate: Double) {
        let segment = SystemMonitorStatusItemController.segment(
            for: .network,
            snapshot: Self.snapshot(usage: 0, rate: rate)
        )
        guard case let .network(upload, download) = segment.content else {
            Issue.record("The network segment has no network content")
            return
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)

        #expect(Self.width(of: "↑", font: font) + Self.width(of: upload, font: font) <= segment.width)
        #expect(Self.width(of: "↓", font: font) + Self.width(of: download, font: font) <= segment.width)
    }

    @Test
    func toolTipAndAccessibilityContainEverySentence() {
        let presentation = SystemMonitorStatusItemController.presentation(
            metrics: allMetrics,
            snapshot: Self.snapshot(usage: 0.5, rate: 1_536)
        )
        let sentences = [
            "CPU 50%",
            "GPU 50%",
            "Memory 50% used",
            "Disk 50% used",
            "Network download 2 KB/s, upload 2 KB/s",
            "Battery 50%, Charging",
        ]

        #expect(presentation.segments.map(\.accessibilityLabel) == sentences)
        #expect(presentation.toolTip == sentences.joined(separator: "\n"))
        #expect(presentation.accessibilityLabel == sentences.joined(separator: ", "))
    }

    @Test(arguments: [[.cpu], [.network], allMetrics] as [Set<SystemMonitorMetric>])
    func imageIsATemplateOfThePresentationWidth(metrics: Set<SystemMonitorMetric>) throws {
        _ = NSApplication.shared
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let presentation = SystemMonitorStatusItemController.presentation(
            metrics: metrics,
            snapshot: Self.snapshot(usage: 0.5, rate: 1_536)
        )

        AppKitSystemMonitorStatusItem(item: item).update(presentation)

        let image = try #require(item.button?.image)
        #expect(image.isTemplate)
        #expect(image.size.width == presentation.width)
    }
}

private extension SystemMonitorStatusItemPresentationTests {
    static func snapshot(usage: Double, rate: Double) -> SystemMonitorSnapshot {
        let used = UInt64(usage * 100)
        return SystemMonitorSnapshot(
            timestamp: Date(timeIntervalSince1970: 1),
            cpuUsage: .available(usage),
            gpuUsage: .available(usage),
            memory: .available(.init(totalBytes: 100, usedBytes: used)),
            disks: [.init(id: "disk", name: "Macintosh HD", totalBytes: 100, usedBytes: used)],
            network: .available(.init(
                totalDownloadedBytes: 0,
                totalUploadedBytes: 0,
                downloadBytesPerSecond: rate,
                uploadBytesPerSecond: rate
            )),
            battery: .available(.init(charge: usage, state: .charging))
        )
    }

    static func width(of text: String, font: NSFont) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: font]).size().width
    }
}
