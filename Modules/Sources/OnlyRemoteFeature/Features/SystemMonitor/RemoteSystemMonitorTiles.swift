import RemoteCore
import SwiftUI

struct RemoteSystemMonitorCPUTile: View {
    let snapshot: SystemMonitorSnapshot
    let history: SystemMonitorHistory
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        let hardware = snapshot.hardware.cpu
        let cores = RemoteSystemMonitorCPUCoresPresentation(groups: snapshot.cpuCoreGroups)

        VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
            RemoteSystemMonitorProcessorHeader(
                title: "CPU",
                symbolName: "cpu",
                tint: .blue,
                processor: hardware,
                usage: snapshot.cpuUsage.value,
                temperature: snapshot.cpuTemperatureCelsius.value
            )
            RemoteSystemMonitorChartView(
                values: history.snapshots.compactMap(\.cpuUsage.value),
                title: "Usage history",
                tint: .blue,
                accessibilityValue: snapshot.cpuUsage.value.map(RemoteSystemMonitorFormat.percentage)
                    ?? RemoteSystemMonitorFormat.unavailable
            )
            if let cores {
                RemoteSystemMonitorCPUCoresView(presentation: cores)
            }
            RemoteSystemMonitorDisclosureButton(title: "Top Processes", isExpanded: isExpanded, action: toggle)
            if isExpanded {
                RemoteSystemMonitorValueRow(title: "Model", value: hardware.model.value ?? RemoteSystemMonitorFormat.unavailable)
                RemoteSystemMonitorValueRow(title: "Physical Cores", value: count(hardware.physicalCoreCount))
                RemoteSystemMonitorValueRow(title: "Logical Cores", value: count(hardware.logicalCoreCount))
                Divider()
                RemoteSystemMonitorProcessList(processes: snapshot.processes, widest: RemoteSystemMonitorFormat.percentage(9.99)) {
                    $0.cpuUsage.value.map(RemoteSystemMonitorFormat.percentage)
                }
            }
        }
        .remoteSystemMonitorTile()
    }

    private func count(_ value: MetricAvailability<Int>) -> String {
        value.value.map { $0.formatted() } ?? RemoteSystemMonitorFormat.unavailable
    }
}

struct RemoteSystemMonitorGPUTile: View {
    let snapshot: SystemMonitorSnapshot
    let history: SystemMonitorHistory

    var body: some View {
        let hardware = snapshot.hardware.gpu
        let usage = snapshot.gpuUsage.value
        let spokenUsage = usage.map(RemoteSystemMonitorFormat.percentage) ?? RemoteSystemMonitorFormat.unavailable

        // Half a row has no room for the model or the temperature in the header, so they are rows.
        VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
            RemoteSystemMonitorTileHeader(
                title: "GPU",
                symbolName: "rectangle.3.group",
                tint: .purple,
                accessibilityValue: spokenUsage
            ) {
                RemoteSystemMonitorHeaderPercentage(usage: usage)
            }
            RemoteSystemMonitorChartView(
                values: history.snapshots.compactMap(\.gpuUsage.value),
                title: "Usage history",
                tint: .purple,
                accessibilityValue: spokenUsage
            )
            VStack(alignment: .leading, spacing: 4) {
                if let temperature = snapshot.gpuTemperatureCelsius.value {
                    RemoteSystemMonitorValueRow(
                        title: "Temperature",
                        value: RemoteSystemMonitorFormat.temperature(temperature),
                        widest: RemoteSystemMonitorFormat.widestTemperature
                    )
                }
                if let gpu = RemoteSystemMonitorGPUPresentation(statistics: snapshot.gpuStatistics) {
                    RemoteSystemMonitorGPURowsView(presentation: gpu)
                }
                if let model = hardware.model.value {
                    RemoteSystemMonitorValueRow(title: "Model", value: model)
                }
                if let cores = hardware.physicalCoreCount.value {
                    RemoteSystemMonitorValueRow(title: "Physical Cores", value: cores.formatted())
                }
            }
        }
        .remoteSystemMonitorTile()
    }
}

private struct RemoteSystemMonitorProcessorHeader: View {
    let title: LocalizedStringKey
    let symbolName: String
    let tint: Color
    let processor: SystemMonitorProcessor
    let usage: Double?
    let temperature: Double?

    var body: some View {
        RemoteSystemMonitorTileHeader(
            title: title,
            symbolName: symbolName,
            tint: tint,
            subtitles: processor.model.value.map { [$0] } ?? [],
            accessibilityValue: [
                usage.map(RemoteSystemMonitorFormat.percentage) ?? RemoteSystemMonitorFormat.unavailable,
                temperature.map(RemoteSystemMonitorFormat.temperature),
                processor.model.value
            ].compactMap { $0 }.joined(separator: ", ")
        ) {
            if let temperature {
                RemoteSystemMonitorReservedText(
                    text: RemoteSystemMonitorFormat.temperature(temperature),
                    widest: RemoteSystemMonitorFormat.widestTemperature
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            RemoteSystemMonitorHeaderPercentage(usage: usage)
        }
    }
}

struct RemoteSystemMonitorMemoryTile: View {
    let snapshot: SystemMonitorSnapshot
    let history: SystemMonitorHistory
    let isExpanded: Bool
    /// A tile sharing its row leaves the details to `RemoteSystemMonitorMemoryDetailsTile`.
    let showsDetailsInside: Bool
    let toggle: () -> Void

    var body: some View {
        let memory = snapshot.memory.value

        VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
            RemoteSystemMonitorTileHeader(
                title: "Memory",
                symbolName: "memorychip",
                tint: .mint,
                accessibilityValue: memory.map { RemoteSystemMonitorFormat.percentage($0.usage) }
                    ?? RemoteSystemMonitorFormat.unavailable
            ) {
                RemoteSystemMonitorHeaderPercentage(usage: memory?.usage)
            }
            if let memory {
                RemoteSystemMonitorChartView(
                    values: history.snapshots.compactMap { $0.memory.value?.usage },
                    title: "Memory usage history",
                    tint: .mint,
                    accessibilityValue: RemoteSystemMonitorFormat.percentage(memory.usage)
                )
                Text("\(RemoteSystemMonitorFormat.memory(memory.usedBytes)) / \(RemoteSystemMonitorFormat.memory(memory.totalBytes))")
                    .font(.footnote)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                RemoteSystemMonitorPressureLabel(pressure: memory.pressure)
                RemoteSystemMonitorDisclosureButton(title: "Top Processes", isExpanded: isExpanded, action: toggle)
                if isExpanded, showsDetailsInside {
                    RemoteSystemMonitorMemoryDetails(memory: memory, processes: snapshot.topMemoryProcesses)
                }
            }
        }
        .remoteSystemMonitorTile()
    }
}

/// The memory details across the page, below the row that holds the memory tile.
struct RemoteSystemMonitorMemoryDetailsTile: View {
    let memory: SystemMonitorMemory
    let processes: [SystemMonitorProcess]

    var body: some View {
        VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
            Text("Memory")
                .font(.footnote.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            RemoteSystemMonitorMemoryDetails(memory: memory, processes: processes)
        }
        .remoteSystemMonitorTile()
    }
}

private struct RemoteSystemMonitorMemoryDetails: View {
    let memory: SystemMonitorMemory
    let processes: [SystemMonitorProcess]

    var body: some View {
        RemoteSystemMonitorValueRow(title: "Compressed", value: RemoteSystemMonitorFormat.memory(memory.compressedBytes))
        RemoteSystemMonitorValueRow(title: "Cached", value: RemoteSystemMonitorFormat.memory(memory.cachedBytes))
        RemoteSystemMonitorValueRow(title: "Swap Used", value: RemoteSystemMonitorFormat.memory(memory.swapUsedBytes))
        Divider()
        Text("Top Processes")
            .font(.footnote.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
        RemoteSystemMonitorProcessList(processes: processes, widest: "999.99 GB") {
            $0.memoryBytes.value.map(RemoteSystemMonitorFormat.memory)
        }
    }
}

private struct RemoteSystemMonitorPressureLabel: View {
    let pressure: MetricAvailability<SystemMonitorMemoryPressure>

    var body: some View {
        let tint: Color? = switch pressure.value {
        case .warning: .orange
        case .critical: .red
        case .normal, nil: nil
        }

        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbolName)
                .foregroundStyle(tint ?? .secondary)
                .accessibilityHidden(true)
            RemoteSystemMonitorValueRow(title: "Memory Pressure", value: description)
        }
        .font(.footnote)
        .padding(.horizontal, tint == nil ? 0 : 6)
        .padding(.vertical, tint == nil ? 0 : 3)
        .background((tint ?? .clear).opacity(0.18), in: .rect(cornerRadius: 6))
    }

    private var description: String {
        switch pressure.value {
        case .normal: String(localized: "Normal")
        case .warning: String(localized: "Warning")
        case .critical: String(localized: "Critical")
        case nil: RemoteSystemMonitorFormat.unavailable
        }
    }

    private var symbolName: String {
        switch pressure.value {
        case .normal: "checkmark.circle"
        case .warning: "exclamationmark.triangle"
        case .critical: "exclamationmark.octagon"
        case nil: "questionmark.circle"
        }
    }
}

struct RemoteSystemMonitorProcessList: View {
    let processes: [SystemMonitorProcess]
    let widest: String
    let value: (SystemMonitorProcess) -> String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Large text leaves no room for a name beside its value.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))

        if processes.isEmpty {
            Text("No process details available")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        ForEach(processes.prefix(8)) { process in
            layout {
                Text(verbatim: process.name)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RemoteSystemMonitorReservedText(
                    text: value(process) ?? RemoteSystemMonitorFormat.unavailable,
                    widest: widest
                )
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, alignment: .trailing)
            }
            .font(.footnote)
            .accessibilityElement(children: .combine)
        }
    }
}

struct RemoteSystemMonitorDiskTile: View {
    let disks: [SystemMonitorDisk]

    var body: some View {
        let single = disks.count == 1 ? disks.first : nil

        VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
            RemoteSystemMonitorTileHeader(
                title: "Disk",
                symbolName: "internaldrive",
                tint: .orange,
                accessibilityValue: single.map { RemoteSystemMonitorFormat.percentage($0.usage) } ?? ""
            ) {
                if let single {
                    RemoteSystemMonitorHeaderPercentage(usage: single.usage)
                }
            }
            if disks.isEmpty {
                RemoteSystemMonitorUnavailableLine()
            } else {
                ForEach(disks) { disk in
                    block(disk, showsPercentage: single == nil)
                }
            }
        }
        .remoteSystemMonitorTile()
    }

    private func block(_ disk: SystemMonitorDisk, showsPercentage: Bool) -> some View {
        let presentation = Self.diskPresentation(disk)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: presentation.name)
                    .foregroundStyle(showsPercentage ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if showsPercentage {
                    Spacer(minLength: 0)
                    RemoteSystemMonitorReservedText(
                        text: RemoteSystemMonitorFormat.percentage(presentation.usage),
                        widest: RemoteSystemMonitorFormat.percentage(1)
                    )
                    .bold()
                }
            }
            ForEach(presentation.rows) { row in
                Text(verbatim: row.value)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }

    static func diskPresentation(_ disk: SystemMonitorDisk) -> RemoteSystemMonitorDiskPresentation {
        RemoteSystemMonitorDiskPresentation(
            name: disk.name,
            usage: disk.usage,
            rows: [
                .init(
                    title: "Used",
                    value: "\(formattedBytes(disk.usedBytes)) / \(formattedBytes(disk.totalBytes))"
                )
            ]
        )
    }

    private static func formattedBytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
    }
}

struct RemoteSystemMonitorDiskPresentation: Equatable {
    struct Row: Equatable, Identifiable {
        let title: String
        let value: String

        var id: String { title }
    }

    let name: String
    let usage: Double
    let rows: [Row]
}

struct RemoteSystemMonitorBatteryTile: View {
    /// `nil` when the battery could not be read.
    let battery: SystemMonitorBattery?

    var body: some View {
        VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
            RemoteSystemMonitorTileHeader(
                title: "Battery",
                symbolName: battery?.symbolName ?? "battery.100percent",
                tint: battery?.isLow == true ? .red : .green,
                accessibilityValue: battery.map { RemoteSystemMonitorFormat.percentage($0.charge) }
                    ?? RemoteSystemMonitorFormat.unavailable
            ) {
                RemoteSystemMonitorHeaderPercentage(usage: battery?.charge)
            }
            if let detail = battery?.detailText() {
                Text(verbatim: detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .remoteSystemMonitorTile()
    }
}
