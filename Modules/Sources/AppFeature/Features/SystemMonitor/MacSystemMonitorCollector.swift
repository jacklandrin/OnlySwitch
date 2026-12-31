import Darwin
import Dispatch
import Foundation
import SystemMonitor

enum ProcessSampler {
    static func topRows(from rows: [SystemMonitorProcess], limit: Int) -> [SystemMonitorProcess] {
        guard limit > 0 else { return [] }

        return rows
            .sorted {
                let lhsUsage = $0.cpuUsage.value ?? 0
                let rhsUsage = $1.cpuUsage.value ?? 0
                if lhsUsage == rhsUsage {
                    return $0.pid < $1.pid
                }
                return lhsUsage > rhsUsage
            }
            .prefix(limit)
            .map { $0 }
    }
}

enum MemoryPressureSampler {
    static func status(
        for event: DispatchSource.MemoryPressureEvent
    ) -> SystemMonitorMemoryPressure {
        if event.contains(.critical) { return .critical }
        if event.contains(.warning) { return .warning }
        return .normal
    }
}

/// Samples macOS system metrics.
///
/// This actor owns all mutable counters so rates cannot be computed from interleaved samples.
/// It uses a deliberately isolated, opt-in-by-platform private IOKit path for Apple Silicon GPU
/// metrics. If that path is absent or changes on a future macOS release, the affected values stay
/// explicitly unavailable.
actor MacSystemMonitorCollector {
    private struct SamplingProfile: Hashable {
        let metrics: Set<SystemMonitorMetric>
        let includeDetails: Bool
    }

    struct CPUTicks {
        let busy: UInt64
        let total: UInt64
    }

    struct NetworkCounters {
        let downloaded: UInt64
        let uploaded: UInt64
    }

    struct ProcessCounters {
        let cpuNanoseconds: UInt64
        let memoryBytes: UInt64?
        let name: String
        let identity: SystemMonitorProcessIdentity?
    }

    struct ProcessCPUBaseline {
        let identity: SystemMonitorProcessIdentity?
        let cpuNanoseconds: UInt64
    }

    private struct SamplingState {
        var previousCPUTicks: CPUTicks?
        var previousCoreTicks: [CPUCoreTicks]?
        var previousNetworkCounters: NetworkCounters?
        var previousProcessCPUTimes: [Int32: ProcessCPUBaseline] = [:]
        var previousNetworkUptime: TimeInterval?
        var previousProcessUptime: TimeInterval?
        var lastCollectedUptime: TimeInterval?
        var latestSnapshot: SystemMonitorSnapshot?
        var latestProcessIdentities: [Int32: SystemMonitorProcessIdentity] = [:]
    }

    private struct SampledSnapshot: Sendable {
        let snapshot: SystemMonitorSnapshot
        let processIdentities: [Int32: SystemMonitorProcessIdentity]
    }

    private var samplingStates: [SamplingProfile: SamplingState] = [:]
    private var publicAddresses = PublicIPAddresses(ipv4: nil, ipv6: nil)
    var memoryPressure: SystemMonitorMemoryPressure = .normal
    private var privateMetricsReader = PrivateAppleSiliconMetricsReader()
    private let memoryPressureSource: any DispatchSourceMemoryPressure
    private var hardware: SystemMonitorHardware?
    private var coreTopology: (cpuCount: Int, topology: CPUCoreTopology)?
    private let publicIPAddressProvider: PublicIPAddressProvider
    private let batteryReader: MacBatteryReader
    /// Once seen, a failed read means "unavailable" instead of "no battery".
    private var isBatteryKnown = false

    init(
        publicIPAddressProvider: PublicIPAddressProvider = PublicIPAddressProvider(),
        batteryReader: MacBatteryReader = .live
    ) {
        self.publicIPAddressProvider = publicIPAddressProvider
        self.batteryReader = batteryReader
        let source = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: .global(qos: .utility))
        memoryPressureSource = source
        source.setEventHandler { [weak self, weak source] in
            guard let source else { return }
            let status = MemoryPressureSampler.status(for: source.data)
            Task { [weak self] in
                await self?.recordMemoryPressure(status)
            }
        }
        source.activate()
    }

    deinit {
        memoryPressureSource.cancel()
        privateMetricsReader.close()
    }

    nonisolated static func liveClient(
        refreshInterval: TimeInterval = 1,
        metrics: Set<SystemMonitorMetric> = Set(SystemMonitorMetric.allCases),
        includeDetails: Bool = true
    ) -> SystemMonitorClient {
        let collector = Self()
        return SystemMonitorClient(
            activateProcess: { target in
                SystemMonitorProcessActivation.activate(target)
            },
            snapshots: {
                collector.snapshotStream(
                    refreshInterval: refreshInterval,
                    metrics: metrics,
                    includeDetails: includeDetails
                )
            }
        )
    }

    nonisolated func snapshotStream(
        refreshInterval: TimeInterval = 1,
        metrics: Set<SystemMonitorMetric> = Set(SystemMonitorMetric.allCases),
        includeDetails: Bool = true
    ) -> AsyncThrowingStream<SystemMonitorSnapshot, Error> {
        let interval = max(refreshInterval, 1)

        return AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                await withTaskGroup(of: Void.self) { group in
                    group.addTask {
                        if await self.takeCPUBaseline(
                            metrics: metrics,
                            includeDetails: includeDetails,
                            maximumAge: interval * 2
                        ) {
                            try? await Task.sleep(for: .milliseconds(250))
                        }
                        while Task.isCancelled == false {
                            let sampled = await self.sampleForStream(
                                metrics: metrics,
                                includeDetails: includeDetails
                            )
                            let enriched = await SystemMonitorProcessActivation.enrich(
                                sampled.snapshot,
                                sampledIdentities: sampled.processIdentities
                            )
                            guard Task.isCancelled == false else { break }
                            continuation.yield(enriched)

                            do {
                                try await Task.sleep(for: .seconds(interval))
                            } catch {
                                break
                            }
                        }
                    }
                    if includeDetails && metrics.contains(.network) {
                        group.addTask {
                            while Task.isCancelled == false {
                                await self.refreshPublicAddresses()

                                do {
                                    try await Task.sleep(for: .seconds(5 * 60))
                                } catch {
                                    break
                                }
                            }
                        }
                    }
                }
                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// CPU usage is a difference between two readings. Taking the first one before a stream starts gives
    /// its first snapshot real values, and a stream that resumes doesn't report the time it was hidden.
    ///
    /// - Returns: `false` when no baseline is needed, or another stream keeps a recent one.
    private func takeCPUBaseline(
        metrics: Set<SystemMonitorMetric>,
        includeDetails: Bool,
        maximumAge: TimeInterval
    ) -> Bool {
        guard metrics.contains(.cpu) else { return false }
        let profile = SamplingProfile(metrics: metrics, includeDetails: includeDetails)
        var state = samplingStates[profile] ?? SamplingState()
        if let lastCollectedUptime = state.lastCollectedUptime,
           ProcessInfo.processInfo.systemUptime - lastCollectedUptime < maximumAge {
            return false
        }
        state.previousCPUTicks = readCPUTicks()
        state.previousCoreTicks = includeDetails ? CPUCoreUsageSampler.readTicks() : nil
        samplingStates[profile] = state
        return true
    }

    func sample(
        metrics: Set<SystemMonitorMetric> = Set(SystemMonitorMetric.allCases),
        includeDetails: Bool = true
    ) -> SystemMonitorSnapshot {
        sampleForStream(metrics: metrics, includeDetails: includeDetails).snapshot
    }

    private func readBattery() -> MetricAvailability<SystemMonitorBattery>? {
        let battery = batteryReader.read(isBatteryKnown: isBatteryKnown)
        if battery != nil { isBatteryKnown = true }
        return battery
    }

    private func sampleForStream(
        metrics: Set<SystemMonitorMetric>,
        includeDetails: Bool
    ) -> SampledSnapshot {
        let profile = SamplingProfile(metrics: metrics, includeDetails: includeDetails)
        var state = samplingStates[profile] ?? SamplingState()
        let uptime = ProcessInfo.processInfo.systemUptime
        if let lastCollectedUptime = state.lastCollectedUptime,
           let latestSnapshot = state.latestSnapshot,
           uptime - lastCollectedUptime < 1 {
            return SampledSnapshot(
                snapshot: latestSnapshot,
                processIdentities: state.latestProcessIdentities
            )
        }

        let now = Date()
        let cpuUsage = (metrics.contains(.cpu) ? readCPUTicks() : nil).map { current in
            defer { state.previousCPUTicks = current }
            guard let previous = state.previousCPUTicks, current.total >= previous.total else { return 0.0 }
            let totalDelta = current.total - previous.total
            guard totalDelta > 0, current.busy >= previous.busy else { return 0.0 }
            return min(max(Double(current.busy - previous.busy) / Double(totalDelta), 0), 1)
        }

        let cpuCoreGroups = includeDetails && metrics.contains(.cpu)
            ? sampleCoreGroups(previousTicks: &state.previousCoreTicks)
            : nil

        let network = (metrics.contains(.network) ? readNetworkCounters() : nil).map { current in
            defer {
                state.previousNetworkCounters = current
                state.previousNetworkUptime = uptime
            }
            let seconds = state.previousNetworkUptime.map { max(uptime - $0, 0) } ?? 0
            return SystemMonitorNetwork(
                totalDownloadedBytes: current.downloaded,
                totalUploadedBytes: current.uploaded,
                downloadBytesPerSecond: NetworkRate.delta(
                    current: current.downloaded,
                    previous: state.previousNetworkCounters?.downloaded,
                    seconds: seconds
                ),
                uploadBytesPerSecond: NetworkRate.delta(
                    current: current.uploaded,
                    previous: state.previousNetworkCounters?.uploaded,
                    seconds: seconds
                ),
                details: includeDetails ? NetworkDetailsSampler.read(publicAddresses: publicAddresses) : nil
            )
        }

        let hardware = includeDetails ? hardwareDetails() : SystemMonitorHardware()
        let privateMetrics = includeDetails && (metrics.contains(.cpu) || metrics.contains(.gpu))
            ? privateMetricsReader.sample(chipModel: hardware.cpu.model.value)
            : nil
        let gpuUsage = metrics.contains(.gpu)
            ? (includeDetails ? privateMetrics?.usage : PrivateAppleSiliconMetricsReader.usage())
            : nil
        let processes: [SystemMonitorProcess]
        var sampledProcessIdentities: [Int32: SystemMonitorProcessIdentity] = [:]
        if includeDetails {
            let elapsed = state.previousProcessUptime.map { max(uptime - $0, 0) } ?? 0
            processes = readProcesses(
                elapsed: elapsed,
                previousProcessCPUTimes: &state.previousProcessCPUTimes,
                sampledProcessIdentities: &sampledProcessIdentities
            )
            state.previousProcessUptime = uptime
        } else {
            processes = []
        }
        let topProcesses = ProcessSampler.topRows(from: processes, limit: 12)
        let memoryProcesses = includeDetails && metrics.contains(.memory)
            ? Array(processes.sortedByMemory().prefix(12))
            : nil
        let shownPIDs = Set((topProcesses + (memoryProcesses ?? [])).map(\.pid))
        sampledProcessIdentities = sampledProcessIdentities.filter { shownPIDs.contains($0.key) }
        let snapshot = SystemMonitorSnapshot(
            timestamp: now,
            cpuUsage: cpuUsage.map(MetricAvailability.available) ?? .unavailable,
            cpuTemperatureCelsius: metrics.contains(.cpu)
                ? privateMetrics?.cpuTemperatureCelsius.map(MetricAvailability.available) ?? .unavailable
                : .unavailable,
            cpuCoreGroups: cpuCoreGroups,
            gpuUsage: gpuUsage.map(MetricAvailability.available) ?? .unavailable,
            gpuTemperatureCelsius: metrics.contains(.gpu)
                ? privateMetrics?.gpuTemperatureCelsius.map(MetricAvailability.available) ?? .unavailable
                : .unavailable,
            gpuStatistics: metrics.contains(.gpu) ? privateMetrics?.gpuStatistics : nil,
            hardware: hardware,
            memory: (metrics.contains(.memory) ? readMemory() : nil)
                .map(MetricAvailability.available) ?? .unavailable,
            disks: metrics.contains(.disk) ? readDisks() : [],
            network: network.map(MetricAvailability.available) ?? .unavailable,
            battery: metrics.contains(.battery) ? readBattery() : nil,
            processes: topProcesses,
            memoryProcesses: memoryProcesses
        )
        state.lastCollectedUptime = uptime
        state.latestSnapshot = snapshot
        state.latestProcessIdentities = sampledProcessIdentities
        samplingStates[profile] = state
        return SampledSnapshot(snapshot: snapshot, processIdentities: sampledProcessIdentities)
    }

    /// `nil` until there is a previous reading to compare with.
    private func sampleCoreGroups(previousTicks: inout [CPUCoreTicks]?) -> [SystemMonitorCPUCoreGroup]? {
        guard let current = CPUCoreUsageSampler.readTicks() else { return nil }
        defer { previousTicks = current }
        guard let usages = CPUCoreUsageSampler.usages(previous: previousTicks, current: current) else { return nil }

        let topology: CPUCoreTopology
        if let coreTopology, coreTopology.cpuCount == current.count {
            topology = coreTopology.topology
        } else {
            topology = CPUCoreTopology.live(cpuCount: current.count)
            coreTopology = (current.count, topology)
        }
        return CPUCoreUsageSampler.groups(usages: usages, topology: topology)
    }

    private func hardwareDetails() -> SystemMonitorHardware {
        if let hardware { return hardware }
        let hardware = Self.readHardware(gpuCoreCount: PrivateAppleSiliconMetricsReader.coreCount())
        self.hardware = hardware
        return hardware
    }

    private func refreshPublicAddresses() async {
        let addresses = await publicIPAddressProvider.addresses()
        guard Task.isCancelled == false else { return }
        publicAddresses = addresses
    }
}
