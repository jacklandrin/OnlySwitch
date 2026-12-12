import Foundation
import RemoteCore

/// Remote first-run selections. IDs come from the production switch catalog, never demo fixtures.
enum RemoteDefaultControls {
    static let orderedIDs: [RemoteControlID] = [
        .init(kind: .builtIn, value: "2"),
        .init(kind: .builtIn, value: "8192"),
        .init(kind: .builtIn, value: "1"),
        .init(kind: .builtIn, value: "16"),
    ]

    static func dashboard(macID: UUID) -> MacDashboardLayout {
        MacDashboardLayout(macID: macID, selectedControlIDs: Set(orderedIDs), order: orderedIDs)
    }

    static func customize(macID: UUID, catalog: RemoteCatalogCache?) -> MacCustomizeLayout {
        let titles = Dictionary((catalog?.controls ?? []).map { ($0.id, $0.localizedTitle) },
                                uniquingKeysWith: { first, _ in first })
        let controls = orderedIDs.map { id in
            let kind = RemoteCustomizeModuleKind.control(id)
            return MacCustomizeLayout.Entry(id: kind.persistentID, size: kind.defaultSize,
                                            title: titles[id] ?? placeholder(for: id)?.localizedTitle)
        }
        let metrics = [SystemMonitorMetric.cpu, .memory].map { metric in
            let kind = RemoteCustomizeModuleKind.systemStatus(metric)
            return MacCustomizeLayout.Entry(id: kind.persistentID, size: kind.defaultSize,
                                            title: RemoteCustomizeStatusPresentation.title(for: metric))
        }
        return MacCustomizeLayout(macID: macID, entries: controls + metrics)
    }

    /// Display only: these placeholders never enter the authoritative catalog or authorize actions.
    static func placeholder(for id: RemoteControlID) -> RemoteControlDescriptor? {
        guard id.kind == .builtIn else { return nil }
        let title: String
        let symbol: String
        let behavior: RemoteControlDescriptor.Behavior
        switch id.value {
        case "2": (title, symbol, behavior) = ("Dark Mode", "circle.lefthalf.filled", .switch)
        case "8192": (title, symbol, behavior) = ("Radio Player", "radio", .player)
        case "1": (title, symbol, behavior) = ("Hide Desktop", "desktopcomputer", .switch)
        case "16": (title, symbol, behavior) = ("Keep Awake", "sun.max", .switch)
        default: return nil
        }
        return RemoteControlDescriptor(
            id: id, title: title, behavior: behavior, icon: .systemSymbol(symbol),
            isAvailable: false, unavailableReason: "Unavailable on this Mac", isDestructive: false,
            supportsStatus: true, supportsSecondaryInformation: false
        )
    }
}
