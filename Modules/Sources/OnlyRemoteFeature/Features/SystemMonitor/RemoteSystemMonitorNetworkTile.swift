import RemoteCore
import SwiftUI

struct RemoteSystemMonitorNetworkTile: View {
    let snapshot: SystemMonitorSnapshot
    let history: SystemMonitorHistory
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        let network = snapshot.network.value

        VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
            RemoteSystemMonitorTileHeader(
                title: "Network",
                symbolName: "network",
                tint: .blue,
                accessibilityValue: network.map(spokenRates) ?? RemoteSystemMonitorFormat.unavailable
            ) {
                if let network {
                    rates(network)
                }
            }
            if let network {
                HStack(spacing: RemoteSystemMonitorTileMetrics.spacing) {
                    sparkline("Download history", tint: .blue) { $0.downloadBytesPerSecond }
                    sparkline("Upload history", tint: .pink) { $0.uploadBytesPerSecond }
                }
                RemoteSystemMonitorDisclosureButton(title: "Network Details", isExpanded: isExpanded, action: toggle)
                if isExpanded {
                    RemoteSystemMonitorNetworkDetailsView(network: network)
                }
            } else {
                RemoteSystemMonitorUnavailableLine()
            }
        }
        .remoteSystemMonitorTile()
    }

    private func spokenRates(_ network: SystemMonitorNetwork) -> String {
        [
            "\(String(localized: "Download")) \(RemoteSystemMonitorFormat.rate(network.downloadBytesPerSecond))",
            "\(String(localized: "Upload")) \(RemoteSystemMonitorFormat.rate(network.uploadBytesPerSecond))"
        ]
        .joined(separator: ", ")
    }

    /// Side by side, or one above the other when both rates do not fit.
    private func rates(_ network: SystemMonitorNetwork) -> some View {
        let download = rate(network.downloadBytesPerSecond, symbolName: "arrow.down", tint: .blue)
        let upload = rate(network.uploadBytesPerSecond, symbolName: "arrow.up", tint: .pink)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                download
                upload
            }
            VStack(alignment: .trailing, spacing: 2) {
                download
                upload
            }
        }
    }

    private func rate(_ bytesPerSecond: Double, symbolName: String, tint: Color) -> some View {
        // Room for the widest rate is reserved, with the arrow kept next to its own value.
        rateLabel(RemoteSystemMonitorFormat.rate(999_900_000), symbolName: symbolName, tint: tint)
            .hidden()
            .overlay(alignment: .trailing) {
                rateLabel(RemoteSystemMonitorFormat.rate(bytesPerSecond), symbolName: symbolName, tint: tint)
            }
    }

    private func rateLabel(_ text: String, symbolName: String, tint: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbolName)
                .font(.caption.bold())
                .foregroundStyle(tint)
            Text(verbatim: text)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func sparkline(
        _ title: LocalizedStringKey,
        tint: Color,
        value: (SystemMonitorNetwork) -> Double
    ) -> some View {
        let values = history.snapshots.compactMap { $0.network.value.map(value) }

        return RemoteSystemMonitorChartView(
            values: values,
            title: title,
            tint: tint,
            scale: .adaptive,
            accessibilityValue: values.last.map(RemoteSystemMonitorFormat.rate) ?? RemoteSystemMonitorFormat.unavailable
        )
    }
}

private struct RemoteSystemMonitorNetworkDetailsView: View {
    let network: SystemMonitorNetwork

    var body: some View {
        VStack(alignment: .leading, spacing: RemoteSystemMonitorTileMetrics.contentSpacing) {
            total("Downloaded", network.totalDownloadedBytes)
            total("Uploaded", network.totalUploadedBytes)
            if let details = network.details {
                if let address = details.publicIPv4Address { row("Public IPv4", address) }
                if let address = details.publicIPv6Address { row("Public IPv6", address) }
                ForEach(details.interfaces) { interface in
                    Divider()
                    interfaceRows(interface)
                }
            } else {
                RemoteSystemMonitorUnavailableLine()
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func interfaceRows(_ interface: SystemMonitorNetworkInterface) -> some View {
        Text(verbatim: interface.displayName)
            .font(.footnote.weight(.semibold))
        if let ssid = interface.ssid { row("Wi-Fi", ssid) }
        if let signal = interface.signalStrength { row("Signal", String(format: String(localized: "%d dBm"), signal)) }
        if let rate = interface.transmitRateMbps { row("Transmit Rate", "\(rate.formatted()) Mbps") }
        if let address = interface.macAddress { row("MAC", address) }
        ForEach(interface.localIPv4Addresses, id: \.self) { row("IPv4", $0) }
        ForEach(interface.localIPv6Addresses, id: \.self) { row("IPv6", $0) }
    }

    private func total(_ title: LocalizedStringKey, _ bytes: UInt64) -> some View {
        RemoteSystemMonitorValueRow(
            title: title,
            value: RemoteSystemMonitorFormat.bytes(Double(bytes)),
            widest: RemoteSystemMonitorFormat.bytes(999_990_000_000)
        )
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        RemoteSystemMonitorValueRow(title: title, value: value)
    }
}
