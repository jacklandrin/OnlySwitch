import SwiftUI
import SystemMonitor

extension SystemMonitorPanelView {
    func batteryCard(_ battery: MetricAvailability<SystemMonitorBattery>?) -> some View {
        SystemMonitorBatteryCard(battery: battery?.value)
    }
}

struct SystemMonitorBatteryCard: View {
    /// `nil` when the battery could not be read.
    let battery: SystemMonitorBattery?

    private var tint: Color { battery?.isLow == true ? .red : .green }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("Battery".localized()).font(.headline)
            } icon: {
                Image(systemName: battery?.symbolName ?? "battery.100percent")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            if let battery {
                HStack(alignment: .firstTextBaseline) {
                    Text(SystemMonitorFormatter.percentage(battery.charge)).font(.title2.bold())
                    if let detail = SystemMonitorBatteryPresentation.detail(battery) {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                ProgressView(value: battery.charge)
                    .tint(tint)
                    .accessibilityHidden(true)
            } else {
                Text("Unavailable".localized()).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .metricCardSurface()
    }
}

#Preview {
    VStack {
        SystemMonitorBatteryCard(battery: .init(charge: 0.8, state: .charging, minutesRemaining: 80))
        SystemMonitorBatteryCard(battery: .init(charge: 0.08, state: .discharging, minutesRemaining: 12))
        SystemMonitorBatteryCard(battery: nil)
    }
    .padding()
    .frame(width: 340)
}
