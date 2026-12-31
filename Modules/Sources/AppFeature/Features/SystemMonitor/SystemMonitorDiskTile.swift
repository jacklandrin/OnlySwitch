import SwiftUI
import SystemMonitor

struct SystemMonitorDiskTile: View {
    let disks: [SystemMonitorDisk]

    var body: some View {
        let single = disks.count == 1 ? disks.first : nil

        VStack(alignment: .leading, spacing: SystemMonitorTileMetrics.contentSpacing) {
            SystemMonitorTileHeader(
                title: "Disk".localized(),
                symbolName: "internaldrive",
                tint: .orange,
                accessibilityValue: single.map { SystemMonitorFormatter.percentage($0.usage) } ?? ""
            ) {
                SystemMonitorHeaderValues(usage: single?.usage)
            }

            if disks.isEmpty {
                SystemMonitorUnavailableLine()
            } else {
                ForEach(disks) { disk in
                    block(disk, showsPercentage: single == nil)
                }
            }
        }
        .systemMonitorTileSurface()
    }

    private func block(_ disk: SystemMonitorDisk, showsPercentage: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if showsPercentage {
                HStack(spacing: 4) {
                    name(disk)
                    Spacer(minLength: 4)
                    Text(SystemMonitorFormatter.percentage(disk.usage))
                        .monospacedDigit()
                        .fontWeight(.semibold)
                }
            }
            SystemMonitorUsageBar(usage: disk.usage, tint: .orange)
                .padding(.vertical, 1)
            Text("%@ / %@".localizedFormat(
                SystemMonitorFormatter.bytes(bytes: Double(disk.usedBytes)),
                SystemMonitorFormatter.bytes(bytes: Double(disk.totalBytes))
            ))
            .monospacedDigit()
            if showsPercentage == false {
                name(disk)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .accessibilityElement(children: .combine)
    }

    private func name(_ disk: SystemMonitorDisk) -> some View {
        Text(disk.name)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(disk.name)
    }
}
