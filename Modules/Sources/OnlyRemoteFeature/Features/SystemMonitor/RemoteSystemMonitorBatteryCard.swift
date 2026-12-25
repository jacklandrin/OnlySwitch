import RemoteCore
import SwiftUI

struct RemoteSystemMonitorBatteryCard: View {
    /// `nil` when the Mac could not read its battery.
    let battery: SystemMonitorBattery?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RemoteSystemMonitorGaugeView(
                presentation: .init(
                    title: SystemMonitorMetric.battery.displayTitleKey,
                    usage: battery.map { .available($0.charge) } ?? .unavailable,
                    accessibilityLabel: String(localized: "Battery")
                ),
                symbol: battery?.symbolName ?? "battery.100percent",
                accent: battery?.isLow == true ? .batteryLow : .battery
            )
            if let detail = battery?.detailText() {
                Text(verbatim: detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    VStack(spacing: 24) {
        RemoteSystemMonitorBatteryCard(battery: .init(charge: 0.8, state: .charging, minutesRemaining: 80))
        RemoteSystemMonitorBatteryCard(battery: .init(charge: 0.08, state: .discharging, minutesRemaining: 12))
    }
    .padding()
}
