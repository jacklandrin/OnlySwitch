import ComposableArchitecture
import SwiftUI
import SystemMonitor

struct SystemMonitorProcessList: View {
    let processes: [SystemMonitorProcess]
    let metric: SystemMonitorMetric
    let store: StoreOf<SystemMonitorReducer>
    @State private var hoveredProcess: Int32?
    @FocusState private var focusedProcess: Int32?

    var body: some View {
        if processes.isEmpty {
            SystemMonitorUnavailableLine(text: "No process details available".localized())
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(processes) { process in
                    let value = processValue(process)
                    if process.activationTarget != nil {
                        activationButton(process, value: value)
                    } else {
                        row(process, value: value)
                    }
                }
            }
        }
    }

    private func activationButton(_ process: SystemMonitorProcess, value: String) -> some View {
        Button {
            store.send(.processTapped(process))
        } label: {
            row(process, value: value)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .focused($focusedProcess, equals: process.pid)
        .background(
            Color.primary.opacity(hoveredProcess == process.pid || focusedProcess == process.pid ? 0.08 : 0),
            in: RoundedRectangle(cornerRadius: 5)
        )
        .onHover { isHovered in
            hoveredProcess = isHovered ? process.pid : nil
        }
        .accessibilityLabel(Text("Activate %@".localizedFormat(process.name)))
        .accessibilityValue(Text(value))
        .accessibilityInputLabels([Text(process.name)])
        .accessibilityHint(Text("Activates the application for this process".localized()))
        .help("Activate %@".localizedFormat(process.name))
    }

    private func row(_ process: SystemMonitorProcess, value: String) -> some View {
        HStack {
            Text(process.name).lineLimit(1)
            Spacer(minLength: 8)
            Text(value).monospacedDigit()
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func processValue(_ process: SystemMonitorProcess) -> String {
        let value: String? = switch metric {
        case .cpu: process.cpuUsage.value.map(SystemMonitorFormatter.percentage)
        case .memory: process.memoryBytes.value.map { SystemMonitorFormatter.bytes(bytes: Double($0)) }
        case .gpu, .disk, .network, .battery: nil
        }
        return value ?? "Unavailable".localized()
    }
}
