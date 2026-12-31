import Foundation
import SystemMonitor

@MainActor
protocol SystemMonitorStatusItemHandle: AnyObject {
    func update(_ presentation: SystemMonitorStatusItemPresentation)
    func setAction(_ action: @escaping @MainActor () -> Void)
    func remove()
    /// Shows an item the user dragged out of the menu bar again.
    func restoreVisibility()
    /// Where the item is on screen, in AppKit coordinates.
    var screenFrame: CGRect? { get }
}

extension SystemMonitorStatusItemHandle {
    func restoreVisibility() {}
    var screenFrame: CGRect? { nil }
}

@MainActor
protocol SystemMonitorStatusItemFactory: AnyObject {
    func makeStatusItem() -> any SystemMonitorStatusItemHandle
}

@MainActor
final class SystemMonitorStatusItemController {
    private let factory: any SystemMonitorStatusItemFactory
    private let clientFactory: @Sendable (TimeInterval, Set<SystemMonitorMetric>) -> SystemMonitorClient
    private let onClick: @MainActor () -> Void
    private let hasInternalBattery: @MainActor () -> Bool
    private var item: (any SystemMonitorStatusItemHandle)?
    private var enabledMetrics: Set<SystemMonitorMetric> = []
    private var refreshInterval: TimeInterval?
    private var latestSnapshot: SystemMonitorSnapshot?
    private var samplingTask: Task<Void, Never>?
    private var samplingGeneration = 0

    init(
        factory: any SystemMonitorStatusItemFactory = AppKitSystemMonitorStatusItemFactory(),
        clientFactory: @escaping @Sendable (TimeInterval, Set<SystemMonitorMetric>) -> SystemMonitorClient = {
            MacSystemMonitorCollector.liveClient(
                refreshInterval: $0,
                metrics: $1,
                includeDetails: false
            )
        },
        hasInternalBattery: @escaping @MainActor () -> Bool = { MacBatteryReader.live.hasInternalBattery() },
        onClick: @escaping @MainActor () -> Void = {}
    ) {
        self.factory = factory
        self.clientFactory = clientFactory
        self.hasInternalBattery = hasInternalBattery
        self.onClick = onClick
    }

    convenience init(
        factory: any SystemMonitorStatusItemFactory,
        client: SystemMonitorClient,
        hasInternalBattery: @escaping @MainActor () -> Bool = { MacBatteryReader.live.hasInternalBattery() },
        onClick: @escaping @MainActor () -> Void = {}
    ) {
        self.init(
            factory: factory,
            clientFactory: { _, _ in client },
            hasInternalBattery: hasInternalBattery,
            onClick: onClick
        )
    }

    func apply(_ preferences: SystemMonitorPreferences) {
        let selectedMetrics = preferences.menuBarMetrics.filter { $0 != .battery || hasInternalBattery() }
        let metricsChanged = selectedMetrics != enabledMetrics
        let intervalChanged = refreshInterval != preferences.refreshInterval
        enabledMetrics = selectedMetrics
        refreshInterval = preferences.refreshInterval

        if metricsChanged {
            updateItem()
            item?.restoreVisibility()
        }

        if item == nil {
            stopSampling()
        } else {
            if metricsChanged || intervalChanged {
                stopSampling()
            }
            startSamplingIfNeeded()
        }
    }

    /// Whether a mouse press there is a click on the item, which decides itself what happens to the list.
    func contains(_ point: CGPoint) -> Bool {
        item?.screenFrame?.contains(point) ?? false
    }

    func receive(_ snapshot: SystemMonitorSnapshot) {
        latestSnapshot = snapshot
        item?.update(Self.presentation(metrics: enabledMetrics, snapshot: snapshot))
    }

    isolated deinit {
        samplingTask?.cancel()
        item?.remove()
    }
}

private extension SystemMonitorStatusItemController {
    func updateItem() {
        guard !enabledMetrics.isEmpty else {
            item?.remove()
            item = nil
            return
        }
        let current: any SystemMonitorStatusItemHandle
        if let item {
            current = item
        } else {
            current = factory.makeStatusItem()
            current.setAction(onClick)
            item = current
        }
        current.update(Self.presentation(metrics: enabledMetrics, snapshot: latestSnapshot))
    }

    func startSamplingIfNeeded() {
        guard samplingTask == nil else { return }
        guard let refreshInterval else { return }
        samplingGeneration += 1
        let generation = samplingGeneration
        let client = clientFactory(refreshInterval, enabledMetrics)

        samplingTask = Task { @MainActor [weak self] in
            do {
                for try await snapshot in client.snapshots() {
                    try Task.checkCancellation()
                    guard let self else { return }
                    self.receive(snapshot)
                }
            } catch is CancellationError {
                // Disabling the final indicator intentionally cancels this stream.
            } catch {
                // Keep the last good value visible. A future preference change can restart it.
            }
            self?.samplingDidFinish(generation: generation)
        }
    }

    func stopSampling() {
        samplingGeneration += 1
        samplingTask?.cancel()
        samplingTask = nil
    }

    func samplingDidFinish(generation: Int) {
        guard samplingGeneration == generation else { return }
        samplingTask = nil
    }
}
