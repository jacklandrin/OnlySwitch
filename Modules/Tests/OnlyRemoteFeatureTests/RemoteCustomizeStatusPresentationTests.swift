import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeStatusPresentationTests {
    private func monitor(
        _ snapshot: SystemMonitorSnapshot?,
        connection: DashboardFeature.ConnectionState = .authenticated,
        message: String? = nil,
        isFresh: Bool = true
    ) -> RemoteSystemMonitorFeature.State {
        var state = RemoteSystemMonitorFeature.State()
        state.connectionState = connection
        state.snapshot = snapshot
        state.hasFreshSnapshot = snapshot != nil && isFresh
        state.availabilityMessage = message
        return state
    }

    private static let percent = FloatingPointFormatStyle<Double>.Percent.percent.precision(.fractionLength(0))

    @Test(arguments: SystemMonitorMetric.allCases)
    func loadsUntilTheFirstSnapshotWhileConnecting(metric: SystemMonitorMetric) {
        #expect(RemoteCustomizeStatusPresentation(metric: metric, state: monitor(nil)).content == .loading)
        #expect(RemoteCustomizeStatusPresentation(metric: metric, state: monitor(nil, connection: .connecting)).content == .loading)
        for connection in [DashboardFeature.ConnectionState.idle, .offline(nil), .revoked] {
            let offline = RemoteCustomizeStatusPresentation(metric: metric, state: monitor(nil, connection: connection))
            #expect(offline.content == .unavailable(message: nil))
            #expect(offline.accessibilityValue == String(localized: "Unavailable"))
        }
        #expect(RemoteCustomizeStatusPresentation(metric: metric, state: monitor(nil)).accessibilityValue == String(localized: "Loading"))
    }

    @Test(arguments: SystemMonitorMetric.allCases)
    func aSnapshotKeptFromAnEarlierVisitLoadsInsteadOfShowingStaleValues(metric: SystemMonitorMetric) {
        let kept = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.5), gpuUsage: .available(0.5))
        for connection in [DashboardFeature.ConnectionState.authenticated, .connecting] {
            let presentation = RemoteCustomizeStatusPresentation(metric: metric, state: monitor(kept, connection: connection, isFresh: false))
            #expect(presentation.content == .loading)
            #expect(presentation.accessibilityValue == String(localized: "Loading"))
        }
        for connection in [DashboardFeature.ConnectionState.idle, .offline(nil), .revoked] {
            let presentation = RemoteCustomizeStatusPresentation(metric: metric, state: monitor(kept, connection: connection, isFresh: false))
            #expect(presentation.content == .unavailable(message: nil))
        }
    }

    @Test func aFreshSnapshotIsShown() {
        let snapshot = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.5))
        let presentation = RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(snapshot, isFresh: true))
        #expect(presentation.content == .usage(fraction: 0.5, detail: nil))
    }

    @Test func aStaleSnapshotStillDefersToTheAvailabilityMessage() {
        let message = "This Mac needs a newer OnlySwitch version to share System Monitor."
        let snapshot = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.5))
        let presentation = RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(snapshot, message: message, isFresh: false))
        #expect(presentation.content == .unavailable(message: message))
    }

    /// Celsius from the Mac, shown in the reader's preferred unit with no fraction digits.
    @Test(arguments: [
        ("en_US", 54.4, "130", "°F"),
        ("en_US", 0.0, "32", "°F"),
        ("de_DE", 54.4, "54", "°C"),
        ("de_DE", 54.6, "55", "°C"),
        ("en_GB", 54.4, "54", "°C"),
        ("fr_FR", -3.2, "3", "°C"),
    ])
    func temperatureFollowsTheLocalesUnit(identifier: String, celsius: Double, number: String, unit: String) {
        let text = RemoteCustomizeStatusPresentation.temperature(celsius, locale: Locale(identifier: identifier))
        #expect(text.hasSuffix(unit), "\(identifier): \(text)")
        #expect(text.contains(number), "\(identifier): \(text)")
        #expect(text.contains(where: { ".,".contains($0) }) == false, "\(identifier) has fraction digits: \(text)")
    }

    @Test func temperatureNoLongerHardCodesCelsius() {
        let text = RemoteCustomizeStatusPresentation.temperature(100, locale: Locale(identifier: "en_US"))
        #expect(text.contains("°C") == false)
        #expect(text.contains("212"))
    }

    @Test func anOlderMacShowsTheMonitorsAvailabilityMessageEvenWithAStaleSnapshot() {
        let message = "This Mac needs a newer OnlySwitch version to share System Monitor."
        let snapshot = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.5))
        let presentation = RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(snapshot, message: message))
        #expect(presentation.content == .unavailable(message: message))
        #expect(presentation.accessibilityValue == message)
    }

    @Test func cpuShowsUsageAndTemperature() {
        let snapshot = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.42), cpuTemperatureCelsius: .available(54.4))
        let presentation = RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(snapshot))
        let temperature = RemoteCustomizeStatusPresentation.temperature(54.4)
        #expect(presentation.content == .usage(fraction: 0.42, detail: temperature))
        #expect(presentation.ringText == 42.formatted())
        #expect(presentation.percentText == 0.42.formatted(Self.percent))
        #expect(presentation.accessibilityValue == "\(0.42.formatted(Self.percent)), \(temperature)")
        #expect(presentation.isCritical == false)
        #expect(presentation.title == "CPU")
        #expect(presentation.symbol == "cpu")
    }

    @Test func gpuWithoutATemperatureHasNoDetail() {
        let snapshot = SystemMonitorSnapshot(timestamp: .now, gpuUsage: .available(0.9))
        let presentation = RemoteCustomizeStatusPresentation(metric: .gpu, state: monitor(snapshot))
        #expect(presentation.content == .usage(fraction: 0.9, detail: nil))
        #expect(presentation.isCritical)
        #expect(presentation.accessibilityValue == 0.9.formatted(Self.percent))
    }

    @Test func usageIsClampedAndNonFiniteOrMissingValuesAreUnavailable() {
        let high = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(1.3))
        #expect(RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(high)).content == .usage(fraction: 1, detail: nil))
        let nan = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(.nan))
        #expect(RemoteCustomizeStatusPresentation(metric: .cpu, state: monitor(nan)).content == .unavailable(message: nil))
        let empty = SystemMonitorSnapshot(timestamp: .now)
        for metric in SystemMonitorMetric.allCases {
            #expect(RemoteCustomizeStatusPresentation(metric: metric, state: monitor(empty)).content == .unavailable(message: nil))
        }
    }

    @Test func memoryAndDiskShowUsedOverTotal() {
        let memory = SystemMonitorMemory(totalBytes: 16_000_000_000, usedBytes: 4_000_000_000)
        let disk = SystemMonitorDisk(id: "disk1", name: "Macintosh HD", totalBytes: 1_000_000_000_000, usedBytes: 250_000_000_000)
        let snapshot = SystemMonitorSnapshot(timestamp: .now, memory: .available(memory), disks: [disk])
        let memoryDetail = "\(RemoteCustomizeStatusPresentation.bytes(4_000_000_000, style: .memory)) / \(RemoteCustomizeStatusPresentation.bytes(16_000_000_000, style: .memory))"
        let diskDetail = "\(RemoteCustomizeStatusPresentation.bytes(250_000_000_000, style: .file)) / \(RemoteCustomizeStatusPresentation.bytes(1_000_000_000_000, style: .file))"
        #expect(RemoteCustomizeStatusPresentation(metric: .memory, state: monitor(snapshot)).content == .usage(fraction: 0.25, detail: memoryDetail))
        #expect(RemoteCustomizeStatusPresentation(metric: .disk, state: monitor(snapshot)).content == .usage(fraction: 0.25, detail: diskDetail))
    }

    @Test func networkShowsDownloadAndUploadRates() {
        let network = SystemMonitorNetwork(totalDownloadedBytes: 0, totalUploadedBytes: 0, downloadBytesPerSecond: 1_500_000, uploadBytesPerSecond: 20_000)
        let snapshot = SystemMonitorSnapshot(timestamp: .now, network: .available(network))
        let presentation = RemoteCustomizeStatusPresentation(metric: .network, state: monitor(snapshot))
        let down = RemoteCustomizeStatusPresentation.rate(1_500_000)
        let up = RemoteCustomizeStatusPresentation.rate(20_000)
        #expect(presentation.content == .network(download: down, upload: up))
        #expect(presentation.ringText == nil)
        #expect(presentation.isCritical == false)
        #expect(presentation.accessibilityValue == "\(String(localized: "Download")) \(down), \(String(localized: "Upload")) \(up)")
    }

    @Test func networkRateHandlesInvalidAndExtremeValues() {
        let zero = RemoteCustomizeStatusPresentation.rate(0)
        for value in [-1.0, .nan, .infinity, -.infinity] {
            #expect(RemoteCustomizeStatusPresentation.rate(value) == zero)
        }
        let maximum = "\(ByteCountFormatter.string(fromByteCount: Int64.max, countStyle: .file))/s"
        #expect(RemoteCustomizeStatusPresentation.rate(.greatestFiniteMagnitude) == maximum)
        #expect(RemoteCustomizeStatusPresentation.rate(Double(Int64.max)) == maximum)
    }

    @Test func titlesAndSymbolsMatchTheSystemMonitorTab() {
        #expect(SystemMonitorMetric.allCases.map(RemoteCustomizeStatusPresentation.title(for:)) == ["CPU", "GPU", "Memory", "Disk", "Network", "Battery"])
        #expect(SystemMonitorMetric.allCases.map(RemoteCustomizeStatusPresentation.symbol(for:)) == [
            "cpu", "rectangle.3.group", "memorychip", "internaldrive", "network", "battery.100percent",
        ])
    }

    @Test func agentsKeepTheirPersistedRawValuesAndLogos() {
        // Persistence contract (`usage.<rawValue>`); never rename.
        #expect(RemoteCustomizeAgent.allCases.map(\.rawValue) == ["codex", "claude"])
        #expect(RemoteCustomizeAgent.allCases.map(\.title) == ["Codex", "Claude"])
        #expect(RemoteCustomizeAgent.allCases.map(\.imageName) == ["openai_logo", "claude_logo"])
    }

    @Test func batteryIsCriticalWhenLowAndNotWhenFull() {
        func presentation(_ battery: SystemMonitorBattery) -> RemoteCustomizeStatusPresentation {
            .init(metric: .battery, state: monitor(.init(timestamp: .now, battery: .available(battery))))
        }
        let full = presentation(.init(charge: 1, state: .full))
        #expect(full.content == .usage(fraction: 1, detail: "Charged"))
        #expect(full.isCritical == false)
        #expect(presentation(.init(charge: 0.08, state: .discharging)).isCritical)
        let charging = presentation(.init(charge: 0.08, state: .charging))
        #expect(charging.isCritical == false)
        #expect(charging.isCharging)
        #expect(charging.symbol == "battery.100percent.bolt")
    }
}
