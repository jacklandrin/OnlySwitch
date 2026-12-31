import SwiftUI
import SystemMonitor

struct SystemMonitorBatteryTile: View {
    /// `nil` when the battery could not be read.
    let battery: SystemMonitorBattery?

    private var tint: Color { battery?.isLow == true ? .red : .green }

    var body: some View {
        VStack(alignment: .leading, spacing: SystemMonitorTileMetrics.contentSpacing) {
            SystemMonitorTileHeader(
                title: "Battery".localized(),
                symbolName: battery?.symbolName ?? "battery.100percent",
                tint: tint,
                accessibilityValue: battery.map { SystemMonitorFormatter.percentage($0.charge) }
                    ?? "Unavailable".localized()
            ) {
                SystemMonitorHeaderValues(usage: battery?.charge)
            }

            if let battery {
                SystemMonitorUsageBar(usage: battery.charge, tint: tint)
                    .padding(.vertical, 1)
                if let detail = SystemMonitorBatteryPresentation.detail(battery) {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                SystemMonitorUnavailableLine()
            }
        }
        .systemMonitorTileSurface()
    }
}

#Preview {
    VStack {
        SystemMonitorBatteryTile(battery: .init(charge: 0.8, state: .charging, minutesRemaining: 80))
        SystemMonitorBatteryTile(battery: .init(charge: 0.08, state: .discharging, minutesRemaining: 12))
        SystemMonitorBatteryTile(battery: nil)
    }
    .padding()
    .frame(width: 150)
}
