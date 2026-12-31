import ComposableArchitecture
import SwiftUI
import SystemMonitor

struct SystemMonitorNetworkTile: View {
    let snapshot: SystemMonitorSnapshot
    let store: StoreOf<SystemMonitorReducer>

    var body: some View {
        let network = snapshot.network.value

        VStack(alignment: .leading, spacing: SystemMonitorTileMetrics.contentSpacing) {
            SystemMonitorTileHeader(
                title: "Network".localized(),
                symbolName: "network",
                tint: .blue,
                accessibilityValue: network.map(spokenRates) ?? "Unavailable".localized()
            ) {
                if let network {
                    rate(network.downloadBytesPerSecond, symbolName: "arrow.down", tint: .blue)
                    rate(network.uploadBytesPerSecond, symbolName: "arrow.up", tint: .pink)
                }
            }

            if let network {
                HStack(spacing: SystemMonitorTileMetrics.spacing) {
                    sparkline("Download history".localized(), tint: .blue) { $0.downloadBytesPerSecond }
                    sparkline("Upload history".localized(), tint: .pink) { $0.uploadBytesPerSecond }
                }

                let isExpanded = store.expandedMetrics.contains(.network)
                SystemMonitorDisclosureButton(title: "Network Details".localized(), isExpanded: isExpanded) {
                    store.send(.toggleExpandedMetric(.network))
                }
                if isExpanded {
                    SystemMonitorNetworkDetailsView(details: network.details)
                }
            } else {
                SystemMonitorUnavailableLine()
            }
        }
        .systemMonitorTileSurface()
    }

    private func spokenRates(_ network: SystemMonitorNetwork) -> String {
        [
            "\("Download".localized()) \(SystemMonitorFormatter.rate(bytesPerSecond: network.downloadBytesPerSecond))",
            "\("Upload".localized()) \(SystemMonitorFormatter.rate(bytesPerSecond: network.uploadBytesPerSecond))"
        ]
        .joined(separator: ", ")
    }

    private func rate(_ bytesPerSecond: Double, symbolName: String, tint: Color) -> some View {
        // Room for the widest rate is reserved, with the arrow kept next to its own value.
        rateLabel("1023 KB/s", symbolName: symbolName, tint: tint)
            .hidden()
            .overlay(alignment: .trailing) {
                rateLabel(
                    SystemMonitorFormatter.rate(bytesPerSecond: bytesPerSecond),
                    symbolName: symbolName,
                    tint: tint
                )
            }
    }

    private func rateLabel(_ text: String, symbolName: String, tint: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbolName)
                .font(.caption2.weight(.bold))
                .foregroundStyle(tint)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func sparkline(
        _ title: String,
        tint: Color,
        value: (SystemMonitorNetwork) -> Double
    ) -> some View {
        SystemMonitorChartView(
            points: store.history.snapshots.map { $0.network.value.map(value) ?? 0 },
            tint: tint,
            accessibilityLabel: title,
            valueDescription: { SystemMonitorFormatter.rate(bytesPerSecond: $0) },
            scale: .adaptive,
            height: SystemMonitorTileMetrics.sparklineHeight
        )
        .help(title)
    }
}
