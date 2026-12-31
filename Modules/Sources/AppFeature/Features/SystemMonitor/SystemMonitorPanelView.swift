import ComposableArchitecture
import SwiftUI
import SystemMonitor
import Utilities

struct SystemMonitorPanelContainer: View {
    @State private var store: StoreOf<SystemMonitorReducer>

    init() {
        _store = State(initialValue: Store(initialState: SystemMonitorReducer.State()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor = MacSystemMonitorCollector.liveClient()
        })
    }

    var body: some View {
        SystemMonitorPanelView(store: store)
    }
}

struct SystemMonitorPanelView: View {
    let store: StoreOf<SystemMonitorReducer>
    @State private var preferences = Preferences.shared.systemMonitorPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: preferences.isCompactMode ? 6 : SystemMonitorTileMetrics.spacing) {
            if let snapshot = store.snapshot {
                if preferences.isCompactMode {
                    ForEach(preferences.panelMetrics(for: snapshot), id: \.self) { metric in
                        SystemMonitorCompactMetricView(metric: metric, snapshot: snapshot)
                    }
                } else {
                    SystemMonitorTileGrid(
                        layout: SystemMonitorPanelLayout(metrics: preferences.panelMetrics(for: snapshot)),
                        snapshot: snapshot,
                        store: store
                    )
                }
            } else if let failure = store.lastFailure {
                ContentUnavailableView(
                    "System Monitor Unavailable".localized(),
                    systemImage: "exclamationmark.triangle",
                    description: Text(failure)
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            } else {
                ProgressView("Loading system status…".localized())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            }
        }
        .padding(15)
        .onAppear {
            store.send(.visibilityChanged(true))
        }
        .onDisappear {
            store.send(.visibilityChanged(false))
        }
        .onReceive(NotificationCenter.default.publisher(for: .systemMonitorPreferencesChanged)) { notification in
            guard let updated = notification.object as? SystemMonitorPreferences else { return }
            preferences = updated
        }
        .alert(
            "Application unavailable".localized(),
            isPresented: Binding(
                get: { store.processActivationFailure != nil },
                set: { isPresented in
                    if isPresented == false {
                        store.send(.dismissProcessActivationFailure)
                    }
                }
            )
        ) {
            Button("OK".localized()) {
                store.send(.dismissProcessActivationFailure)
            }
        } message: {
            Text("The application for this process is no longer available.".localized())
        }
    }
}
