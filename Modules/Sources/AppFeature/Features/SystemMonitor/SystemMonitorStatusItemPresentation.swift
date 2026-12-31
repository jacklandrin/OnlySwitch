import Extensions
import Foundation
import SystemMonitor

/// One metric's part of the combined menu-bar item.
struct SystemMonitorStatusItemSegment: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case value(label: String, value: String)
        case network(upload: String, download: String)
    }

    let metric: SystemMonitorMetric
    let content: Content
    let accessibilityLabel: String

    /// Fixed per metric, so that the item never resizes when a reading changes.
    var width: CGFloat {
        metric == .network ? 42 : 30
    }
}

struct SystemMonitorStatusItemPresentation: Equatable, Sendable {
    static let segmentSpacing: CGFloat = 4

    let segments: [SystemMonitorStatusItemSegment]

    var width: CGFloat {
        segments.reduce(0) { $0 + $1.width }
            + Self.segmentSpacing * CGFloat(max(segments.count - 1, 0))
    }

    var toolTip: String {
        segments.map(\.accessibilityLabel).joined(separator: "\n")
    }

    var accessibilityLabel: String {
        segments.map(\.accessibilityLabel).joined(separator: ", ")
    }
}

extension SystemMonitorStatusItemController {
    static func presentation(
        metrics: Set<SystemMonitorMetric>,
        snapshot: SystemMonitorSnapshot?
    ) -> SystemMonitorStatusItemPresentation {
        .init(segments: SystemMonitorMetric.allCases
            .filter(metrics.contains)
            .map { segment(for: $0, snapshot: snapshot) })
    }

    static func segment(
        for metric: SystemMonitorMetric,
        snapshot: SystemMonitorSnapshot?
    ) -> SystemMonitorStatusItemSegment {
        switch metric {
        case .cpu:
            let value = percentageText(snapshot?.cpuUsage.value)
            return valueSegment(metric, "CPU", value, "CPU %@".localizeWithFormat(arguments: value))

        case .gpu:
            let value = percentageText(snapshot?.gpuUsage.value)
            return valueSegment(metric, "GPU", value, "GPU %@".localizeWithFormat(arguments: value))

        case .memory:
            let value = percentageText(snapshot?.memory.value.flatMap {
                $0.totalBytes > 0 ? Double($0.usedBytes) / Double($0.totalBytes) : nil
            })
            return valueSegment(metric, "MEM", value, "Memory %@ used".localizeWithFormat(arguments: value))

        case .disk:
            let value = percentageText(snapshot?.disks.first?.usage)
            return valueSegment(metric, "SSD", value, "Disk %@ used".localizeWithFormat(arguments: value))

        case .network:
            return networkSegment(snapshot)

        case .battery:
            let battery = snapshot?.battery?.value
            let value = percentageText(battery?.charge)
            let spoken = [value, battery.flatMap { SystemMonitorBatteryPresentation.detail($0) }]
                .compactMap { $0 }.joined(separator: ", ")
            return valueSegment(metric, "BAT", value, "Battery %@".localizeWithFormat(arguments: spoken))
        }
    }
}

private extension SystemMonitorStatusItemController {
    static func percentageText(_ value: Double?) -> String {
        value.map(SystemMonitorStatusItemFormatter.percentage) ?? "—"
    }

    static func valueSegment(
        _ metric: SystemMonitorMetric,
        _ label: String,
        _ value: String,
        _ accessibilityLabel: String
    ) -> SystemMonitorStatusItemSegment {
        .init(
            metric: metric,
            content: .value(label: label, value: value),
            accessibilityLabel: accessibilityLabel
        )
    }

    static func networkSegment(_ snapshot: SystemMonitorSnapshot?) -> SystemMonitorStatusItemSegment {
        let network = snapshot?.network.value
        let download = network?.downloadBytesPerSecond
        let upload = network?.uploadBytesPerSecond
        let compact = { (rate: Double?) in
            rate.map(SystemMonitorStatusItemFormatter.compactRate) ?? "—"
        }
        let spoken = { (rate: Double?) in
            rate.map(SystemMonitorStatusItemFormatter.rate) ?? "—"
        }
        return .init(
            metric: .network,
            content: .network(upload: compact(upload), download: compact(download)),
            accessibilityLabel: "Network download %@, upload %@".localizeWithFormat(
                arguments: spoken(download),
                spoken(upload)
            )
        )
    }
}

/// Compact, whole-number values for fixed-width menu-bar indicators.
///
/// The richer monitor panel deliberately continues to use `SystemMonitorFormatter`,
/// which retains its existing precision.
enum SystemMonitorStatusItemFormatter {
    static func rate(bytesPerSecond: Double) -> String {
        "\(bytes(bytes: bytesPerSecond))/s"
    }

    /// At most four characters, for the menu-bar image only. The unit is chosen after rounding.
    static func compactRate(bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0 else { return "0K" }

        let kilobytes = bytesPerSecond / 1_024
        if kilobytes.rounded() < 1_000 {
            return "\(Int(kilobytes.rounded()))K"
        }

        let megabytes = kilobytes / 1_024
        if megabytes.rounded() < 1_000 {
            return compact(megabytes, unit: "M")
        }

        return compact(min(megabytes / 1_024, 999), unit: "G")
    }

    static func percentage(_ value: Double) -> String {
        guard !value.isNaN else { return "—" }
        let percentage = min(max(value, 0), 1) * 100
        return "\(Int(percentage.rounded()))%"
    }

    /// One decimal below ten, whole numbers from there on.
    private static func compact(_ value: Double, unit: String) -> String {
        let tenths = Int((value * 10).rounded())
        guard tenths < 100 else { return "\(Int(value.rounded()))\(unit)" }
        return "\(tenths / 10).\(tenths % 10)\(unit)"
    }

    private static func bytes(bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var value = bytes.isFinite ? max(bytes, 0) : 0
        var unitIndex = 0

        while value >= 1_024, unitIndex < units.count - 1 {
            value /= 1_024
            unitIndex += 1
        }

        // Keeps the integer conversion in range for absurdly large readings.
        let roundedValue = min(value, 999_999).rounded()
        return "\(Int(roundedValue)) \(units[unitIndex])"
    }
}
