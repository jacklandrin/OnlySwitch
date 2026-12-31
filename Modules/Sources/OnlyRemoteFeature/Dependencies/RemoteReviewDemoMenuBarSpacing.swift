import RemoteCore

/// The review demo's Mac: four apps, each remembering the spacing it was opened with.
struct RemoteReviewDemoMenuBarSpacing: Sendable {
    private struct App: Sendable {
        let id: String
        let name: String
        let hasDockIcon: Bool
        var needsCare = false
        var openedSpacing: Int
    }

    private var spacing = 16
    private var revision: UInt64 = 1
    private var apps: [App] = [
        .init(id: "demo.clipboard|101|1", name: "Clipboard Shelf", hasDockIcon: false, openedSpacing: 16),
        .init(id: "demo.weather|102|1", name: "Weather Line", hasDockIcon: false, openedSpacing: 16),
        .init(id: "demo.notes|103|1", name: "Quick Notes", hasDockIcon: true, openedSpacing: 16),
        .init(id: "demo.call|104|1", name: "Call Bar", hasDockIcon: false, needsCare: true, openedSpacing: 16),
    ]

    var snapshot: RemoteMenuBarSpacingSnapshot { snapshot(isUpdatingApps: false) }

    func snapshot(isUpdatingApps: Bool) -> RemoteMenuBarSpacingSnapshot {
        .init(
            revision: revision,
            spacing: spacing,
            appsStatus: .complete,
            apps: apps.map {
                .init(
                    id: $0.id, name: $0.name, hasDockIcon: $0.hasDockIcon,
                    isPending: $0.openedSpacing != spacing,
                    needsCare: $0.needsCare
                )
            },
            manualNames: [],
            ownAppIsPending: false,
            isApplying: false,
            completed: 0,
            total: 0,
            problems: [],
            isUpdatingApps: isUpdatingApps
        )
    }

    mutating func perform(_ command: RemoteMenuBarSpacingCommand) {
        switch command {
        case let .setSpacing(value): spacing = min(max(value, 0), 24)
        case .reset: spacing = 16
        case .refreshApps: break
        case let .apply(appIDs):
            for index in apps.indices where appIDs.contains(apps[index].id) {
                apps[index].openedSpacing = spacing
            }
        }
        revision += 1
    }
}
