import RemoteCore

/// The GPU readings worth showing. `nil` when there is none, so the whole block is left out.
struct RemoteSystemMonitorGPUPresentation: Equatable {
    struct Row: Equatable, Identifiable {
        enum Kind: Equatable, Hashable {
            case renderer
            case tiler
        }

        let kind: Kind
        let fraction: Double

        var id: Kind { kind }
    }

    let usageRows: [Row]
    let memoryInUseBytes: UInt64?

    init?(statistics: SystemMonitorGPUStatistics?) {
        guard let statistics else { return nil }
        let readings: [(Row.Kind, Double?)] = [
            (.renderer, statistics.rendererUsage),
            (.tiler, statistics.tilerUsage)
        ]
        usageRows = readings.compactMap { kind, value in
            guard let value, value.isFinite else { return nil }
            return Row(kind: kind, fraction: min(max(value, 0), 1))
        }
        memoryInUseBytes = statistics.memoryInUseBytes
        guard usageRows.isEmpty == false || memoryInUseBytes != nil else { return nil }
    }
}
