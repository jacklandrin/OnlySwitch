import Foundation
import RemoteCore

/// What a placed System Status module shows, derived from the System Monitor tab's state.
struct RemoteCustomizeStatusPresentation: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case loading
        /// `message` explains why when the Mac says so (for example an older OnlySwitch).
        case unavailable(message: String?)
        /// `fraction` is 0...1. `detail` is a secondary reading: temperature or "used / total".
        case usage(fraction: Double, detail: String?)
        case network(download: String, upload: String)
    }

    var metric: SystemMonitorMetric
    var content: Content
    /// Set only for a fresh battery reading.
    private(set) var battery: SystemMonitorBattery?

    init(metric: SystemMonitorMetric, content: Content) {
        self.metric = metric
        self.content = content
    }

    init(metric: SystemMonitorMetric, state: RemoteSystemMonitorFeature.State) {
        self.metric = metric
        if let message = state.availabilityMessage {
            content = .unavailable(message: message)
        } else if state.hasFreshSnapshot, let snapshot = state.snapshot {
            content = Self.content(for: metric, snapshot: snapshot)
            battery = metric == .battery ? snapshot.battery?.value : nil
        } else {
            switch state.connectionState {
            case .authenticated, .connecting: content = .loading
            case .idle, .offline, .revoked: content = .unavailable(message: nil)
            }
        }
    }

    var title: String { Self.title(for: metric) }
    var symbol: String { battery?.symbolName ?? Self.symbol(for: metric) }
    var isCharging: Bool { battery?.state == .charging }

    /// Nearly saturated, or for the battery nearly empty; the module turns red, as in OnlyControl.
    var isCritical: Bool {
        if metric == .battery { return battery?.isLow ?? false }
        if case let .usage(fraction, _) = content { return fraction >= 0.9 }
        return false
    }

    var percentText: String? {
        guard case let .usage(fraction, _) = content else { return nil }
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// The number inside the ring; the ring itself conveys "percent".
    var ringText: String? {
        guard case let .usage(fraction, _) = content else { return nil }
        return Int((fraction * 100).rounded()).formatted()
    }

    var accessibilityValue: String {
        switch content {
        case .loading:
            String(localized: "Loading")
        case let .unavailable(message):
            message ?? String(localized: "Unavailable")
        case let .usage(_, detail):
            [percentText, detail].compactMap { $0 }.joined(separator: ", ")
        case let .network(download, upload):
            "\(String(localized: "Download")) \(download), \(String(localized: "Upload")) \(upload)"
        }
    }

    static func title(for metric: SystemMonitorMetric) -> String {
        switch metric {
        case .cpu: String(localized: "CPU")
        case .gpu: String(localized: "GPU")
        case .memory: String(localized: "Memory")
        case .disk: String(localized: "Disk")
        case .network: String(localized: "Network")
        case .battery: String(localized: "Battery")
        }
    }

    /// Same symbols as the System Monitor tab.
    static func symbol(for metric: SystemMonitorMetric) -> String {
        switch metric {
        case .cpu: "cpu"
        case .gpu: "rectangle.3.group"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .battery: "battery.100percent"
        }
    }

    static func temperature(_ celsius: Double, locale: Locale = .autoupdatingCurrent) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(
            .measurement(width: .abbreviated, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0)))
                .locale(locale)
        )
    }

    static func bytes(_ value: UInt64, style: ByteCountFormatter.CountStyle) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: style)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        let value = bytesPerSecond.isFinite ? max(bytesPerSecond, 0) : 0
        let count = value >= Double(Int64.max) ? Int64.max : Int64(value)
        return "\(ByteCountFormatter.string(fromByteCount: count, countStyle: .file))/s"
    }

    private static func content(for metric: SystemMonitorMetric, snapshot: SystemMonitorSnapshot) -> Content {
        switch metric {
        case .cpu:
            usage(snapshot.cpuUsage.value, detail: snapshot.cpuTemperatureCelsius.value.map { temperature($0) })
        case .gpu:
            usage(snapshot.gpuUsage.value, detail: snapshot.gpuTemperatureCelsius.value.map { temperature($0) })
        case .memory:
            snapshot.memory.value.map {
                usage($0.usage, detail: "\(bytes($0.usedBytes, style: .memory)) / \(bytes($0.totalBytes, style: .memory))")
            } ?? .unavailable(message: nil)
        case .disk:
            snapshot.disks.first.map {
                usage($0.usage, detail: "\(bytes($0.usedBytes, style: .file)) / \(bytes($0.totalBytes, style: .file))")
            } ?? .unavailable(message: nil)
        case .network:
            snapshot.network.value.map {
                .network(download: rate($0.downloadBytesPerSecond), upload: rate($0.uploadBytesPerSecond))
            } ?? .unavailable(message: nil)
        case .battery:
            usage(snapshot.battery?.value?.charge, detail: snapshot.battery?.value?.detailText())
        }
    }

    private static func usage(_ value: Double?, detail: String?) -> Content {
        guard let value, value.isFinite else { return .unavailable(message: nil) }
        return .usage(fraction: min(max(value, 0), 1), detail: detail)
    }
}
