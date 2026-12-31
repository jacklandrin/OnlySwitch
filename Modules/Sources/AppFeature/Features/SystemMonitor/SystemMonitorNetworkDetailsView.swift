import SwiftUI
import SystemMonitor

struct SystemMonitorNetworkDetailsView: View {
    let details: SystemMonitorNetworkDetails?

    var body: some View {
        if let details {
            VStack(alignment: .leading, spacing: 8) {
                if details.interfaces.isEmpty {
                    SystemMonitorUnavailableLine(text: "No active Wi-Fi or Ethernet interface".localized())
                } else {
                    ForEach(Array(details.interfaces.enumerated()), id: \.element.id) { index, interface in
                        if index > 0 { Divider() }
                        interfaceDetails(interface)
                    }
                }

                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Label("Addresses".localized(), systemImage: "network.badge.shield.half.filled")
                        .font(.caption.weight(.semibold))
                    row("Public IPv4".localized(), value: details.publicIPv4Address ?? "Unavailable".localized())
                    row("Public IPv6".localized(), value: details.publicIPv6Address ?? "Unavailable".localized())
                    Text("Public IP addresses are retrieved from the ipify service.".localized())
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            SystemMonitorUnavailableLine(text: "Network details unavailable".localized())
        }
    }

    private func interfaceDetails(_ interface: SystemMonitorNetworkInterface) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(interface.displayName, systemImage: symbolName(interface.kind))
                .font(.caption.weight(.semibold))

            row("Interface".localized(), value: interface.name)
            row("Status".localized(), value: interface.isActive ? "Up".localized() : "Down".localized())
            if let ssid = interface.ssid, ssid.isEmpty == false {
                row("Network".localized(), value: ssid)
            }
            if let signalStrength = interface.signalStrength {
                row("Signal".localized(), value: "%d dBm".localizedFormat(signalStrength))
            }
            if let transmitRate = interface.transmitRateMbps, transmitRate > 0 {
                row("Transmit rate".localized(), value: "%.0f Mbps".localizedFormat(transmitRate))
            }
            if let macAddress = interface.macAddress {
                row("Hardware address".localized(), value: macAddress)
            }
            if interface.localIPv4Addresses.isEmpty == false {
                row("Local IPv4".localized(), value: interface.localIPv4Addresses.joined(separator: ", "))
            }
            if interface.localIPv6Addresses.isEmpty == false {
                row("Local IPv6".localized(), value: interface.localIPv6Addresses.joined(separator: ", "))
            }
        }
    }

    private func row(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .font(.caption)
    }

    private func symbolName(_ kind: SystemMonitorNetworkInterface.Kind) -> String {
        switch kind {
        case .wifi: "wifi"
        case .ethernet: "cable.connector.horizontal"
        case .other: "network"
        }
    }
}
