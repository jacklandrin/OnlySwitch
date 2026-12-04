import Defines
import Foundation
import OnlyWidgetFeature
import RemoteCore
import Switches

@MainActor
final class WidgetStatusPublisher {
    private var polling: Task<Void, Never>?
    private var evolutionRefresh: Task<Void, Never>?
    private var observers: [Task<Void, Never>] = []
    private var isRefreshing = false
    private var needsRefresh = false
    private var lastEvolutionRefresh = Date.distantPast
    private var evolutionIDs: Set<UUID> = []

    func start() {
        guard polling == nil else { return }
        WidgetSwitchStatus.clear()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        let statusEvents: [Notification.Name] = [
            .refreshEvolutionWidgetStatus, .refreshSingleSwitchStatus, .changeSettings
        ]
        observers = statusEvents.map { name in
            Task { [weak self] in
                for await notification in NotificationCenter.default.notifications(named: name) {
                    guard !Task.isCancelled else { return }
                    let refreshEvolutions = notification.name == .refreshEvolutionWidgetStatus
                    await self?.refresh(forceEvolutions: refreshEvolutions)
                }
            }
        }
    }

    func stop() {
        polling?.cancel()
        polling = nil
        evolutionRefresh?.cancel()
        evolutionRefresh = nil
        observers.forEach { $0.cancel() }
        observers.removeAll()
        WidgetSwitchStatus.clear()
    }

    private func refresh(forceEvolutions: Bool = false) async {
        if forceEvolutions { lastEvolutionRefresh = .distantPast }
        guard !isRefreshing else {
            needsRefresh = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            needsRefresh = false
            await publishCurrentWidgets()
        } while needsRefresh && !Task.isCancelled
    }

    private func publishCurrentWidgets() async {
        guard let configured = try? await WidgetSwitchStatus.configuredControls() else { return }
        var builtIns: [String: WidgetSwitchState] = [:]
        for type in configured.builtIns where type.barInfo().controlType != .Button {
            builtIns[String(type.legacyIdentifier)] = WidgetSwitchState(await ExternalSwitchStatus.read(type))
        }
        guard !Task.isCancelled else { return }
        WidgetSwitchStatus.publish(.init(states: builtIns, updatedAt: .now), kind: WidgetSwitchStatus.builtInKind)

        refreshEvolutions(configured.evolutions)
    }

    private func refreshEvolutions(_ ids: Set<UUID>) {
        let now = Date.now
        guard evolutionRefresh == nil,
              ids != evolutionIDs || now.timeIntervalSince(lastEvolutionRefresh) >= 60
        else { return }
        evolutionIDs = ids
        lastEvolutionRefresh = now
        evolutionRefresh = Task { [weak self] in
            await Self.publishEvolutions(ids)
            if !Task.isCancelled { self?.evolutionRefresh = nil }
        }
    }

    private static func publishEvolutions(_ ids: Set<UUID>) async {
        let provider = RemoteCatalogProvider.live
        var evolutions: [String: WidgetSwitchState] = [:]
        for id in ids {
            guard !Task.isCancelled else { return }
            let status = try? await provider.status(.init(kind: .evolution, value: id.uuidString), 0)
            evolutions[id.uuidString] = WidgetSwitchState(status?.isAvailable == true ? status?.isOn : nil)
        }
        guard !Task.isCancelled else { return }
        WidgetSwitchStatus.publish(.init(states: evolutions, updatedAt: .now), kind: WidgetSwitchStatus.evolutionKind)
    }
}

extension Notification.Name {
    static let refreshEvolutionWidgetStatus = Notification.Name("refreshEvolutionWidgetStatus")
}
