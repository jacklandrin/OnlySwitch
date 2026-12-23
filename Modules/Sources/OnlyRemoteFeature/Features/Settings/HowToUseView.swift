import SwiftUI

struct HowToUseView: View {
    var body: some View {
        List {
            Section {
                Link("OnlySwitch Index", destination: URL(string: "https://onlyswitch.click")!)
            }

            Section {
                Label("Mac", systemImage: "desktopcomputer")
                    .font(.headline)
                Text("Enable iOS Remote Access and start pairing in OnlySwitch on your Mac.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Label("Pair a Mac", systemImage: "link")
                    .font(.headline)
                Text("Scan the QR code on your Mac or enter the pairing code.")
                    .foregroundStyle(.secondary)
                Text("OnlyRemote tries the local network first, then Tailscale. Connect both devices to Tailscale for remote access.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Label("Settings", systemImage: "checklist")
                    .font(.headline)
                Text("Choose controls in Settings to add them here.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Label("Dashboard", systemImage: "square.grid.2x2")
                    .font(.headline)
                Text("Tap a dashboard tile to control the selected Mac. Disabled controls explain why they’re unavailable.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("How to Use")
    }
}
