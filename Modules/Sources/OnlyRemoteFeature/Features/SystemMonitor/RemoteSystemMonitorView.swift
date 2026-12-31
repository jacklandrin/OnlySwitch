import ComposableArchitecture
import RemoteCore
import SwiftUI

struct RemoteSystemMonitorView: View {
    @Environment(\.remotePageBottomInset) private var bottomInset

    @Bindable var store: StoreOf<RemoteSystemMonitorFeature>
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Zero until the page has been measured.
    @State private var contentWidth: CGFloat = 0

    private static let pagePadding: CGFloat = 16

    var body: some View {
        Group {
            if store.layout != nil && store.displayedMetrics.isEmpty {
                ContentUnavailableView {
                    Label("No System Monitor Widgets", systemImage: "rectangle.stack.badge.minus")
                } description: {
                    Text("Choose the widgets shown on this Mac.")
                } actions: {
                    Button("Configure System Monitor") {
                        store.send(.configureButtonTapped)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if let snapshot = store.snapshot {
                ScrollView {
                    tileContainer(snapshot)
                        .padding(Self.pagePadding)
                        .padding(.bottom, bottomInset)
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { width in
                    contentWidth = max(0, width - Self.pagePadding * 2)
                }
            } else if let message = store.availabilityMessage {
                ContentUnavailableView(
                    "System Monitor Unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            } else if store.selectedMacID == nil {
                ContentUnavailableView(
                    "No Mac Selected",
                    systemImage: "desktopcomputer",
                    description: Text("Select a paired Mac from the navigation bar.")
                )
            } else if store.connectionState != .authenticated {
                ContentUnavailableView(
                    "System Monitor Unavailable",
                    systemImage: "wifi.slash",
                    description: Text("The selected Mac is offline.")
                )
            } else {
                ProgressView("Loading system status…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("System Monitor")
    }

    @ViewBuilder
    private func tileContainer(_ snapshot: SystemMonitorSnapshot) -> some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: RemoteSystemMonitorTileMetrics.spacing) {
                tileGrid(snapshot)
            }
        } else {
            tileGrid(snapshot)
        }
    }

    private func tileGrid(_ snapshot: SystemMonitorSnapshot) -> some View {
        let mode = contentWidth == 0
            ? .regular
            : RemoteSystemMonitorTileLayout.mode(contentWidth: contentWidth, dynamicTypeSize: dynamicTypeSize)
        return RemoteSystemMonitorTileGrid(
            layout: .init(metrics: store.displayedMetrics, mode: mode),
            snapshot: snapshot,
            store: store
        )
    }
}
