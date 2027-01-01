import ComposableArchitecture
import SwiftUI
import SystemMonitor
import Utilities

/// The panel with its own monitor, which samples only while the panel is on screen.
struct SystemMonitorPanelContainer: View {
    @State private var store: StoreOf<SystemMonitorReducer>
    @State private var isWindowVisible = false

    init() {
        self.init(store: Store(initialState: SystemMonitorReducer.State()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor = MacSystemMonitorCollector.liveClient()
        })
    }

    init(store: StoreOf<SystemMonitorReducer>) {
        _store = State(initialValue: store)
    }

    var body: some View {
        SystemMonitorPanelView(store: store)
            .background(WindowVisibilityReader { isWindowVisible = $0 }.accessibilityHidden(true))
            // A closed popover keeps its views mounted, so onDisappear is not enough.
            .onChange(of: isWindowVisible) { _, isVisible in
                store.send(.visibilityChanged(isVisible))
            }
            .onDisappear {
                store.send(.visibilityChanged(false))
            }
    }
}

/// Only shows the monitor. The owner of the store starts and stops sampling.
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
