import RemoteCore

/// The CPU core groups worth showing. `nil` when there is no core, so the whole block is left out.
struct RemoteSystemMonitorCPUCoresPresentation: Equatable {
    struct Group: Equatable, Identifiable {
        let id: Int
        let kind: SystemMonitorCPUCoreGroup.Kind
        let fractions: [Double]
        let average: Double
    }

    let groups: [Group]

    init?(groups: [SystemMonitorCPUCoreGroup]?) {
        let filled = (groups ?? []).filter { $0.usages.isEmpty == false }
        guard filled.isEmpty == false else { return nil }
        self.groups = filled.enumerated().map { index, group in
            // A core with an unreadable value stays in place as idle, so the bars keep their positions.
            let fractions = group.usages.map { $0.isFinite ? min(max($0, 0), 1) : 0 }
            return Group(
                id: index,
                kind: group.kind,
                fractions: fractions,
                average: fractions.reduce(0, +) / Double(fractions.count)
            )
        }
    }
}
