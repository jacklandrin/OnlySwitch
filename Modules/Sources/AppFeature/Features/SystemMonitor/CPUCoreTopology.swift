import Foundation
import IOKit
import SystemMonitor

/// Which logical CPUs belong to which core type, fastest type first.
struct CPUCoreTopology: Equatable, Sendable {
    struct PerformanceLevel: Equatable, Sendable {
        let name: String
        let logicalCPUCount: Int
    }

    struct Group: Equatable, Sendable {
        let kind: SystemMonitorCPUCoreGroup.Kind
        let cpuIndices: [Int]
    }

    let groups: [Group]

    /// Device tree cluster letters, fastest first.
    private static let clusterRanking = ["P", "M", "E"]

    /// - Parameters:
    ///   - levels: The `hw.perflevel*` entries, fastest first.
    ///   - clusterTypes: Cluster letter by logical CPU index.
    static func make(
        cpuCount: Int,
        levels: [PerformanceLevel],
        clusterTypes: [Int: String]
    ) -> Self {
        guard cpuCount > 0 else { return Self(groups: []) }
        let indices = Array(0 ..< cpuCount)
        let fallback = Self(groups: [Group(kind: .unknown, cpuIndices: indices)])
        guard levels.map(\.logicalCPUCount).reduce(0, +) == cpuCount else { return fallback }
        if levels.count == 1 {
            return Self(groups: [Group(kind: kind(levelName: levels[0].name), cpuIndices: indices)])
        }

        let letters = clusterRanking.filter { clusterTypes.values.contains($0) }
        guard clusterTypes.count == cpuCount,
              indices.allSatisfy({ clusterTypes[$0].map(clusterRanking.contains) == true }),
              letters.count == levels.count else { return fallback }

        var groups: [Group] = []
        for (letter, level) in zip(letters, levels) {
            let members = indices.filter { clusterTypes[$0] == letter }
            guard members.count == level.logicalCPUCount else { return fallback }
            groups.append(Group(kind: kind(levelName: level.name), cpuIndices: members))
        }
        return Self(groups: groups)
    }

    private static func kind(levelName: String) -> SystemMonitorCPUCoreGroup.Kind {
        switch levelName.lowercased() {
        case "super": .superCore
        case "performance": .performance
        case "efficiency": .efficiency
        default: .unknown
        }
    }
}

extension CPUCoreTopology {
    static func live(cpuCount: Int) -> Self {
        make(cpuCount: cpuCount, levels: readPerformanceLevels(), clusterTypes: readClusterTypes())
    }

    private static func readPerformanceLevels() -> [PerformanceLevel] {
        guard let count = MacSystemMonitorCollector.readSysctlInt("hw.nperflevels") else { return [] }
        return (0 ..< count).compactMap { level in
            guard let cpus = MacSystemMonitorCollector.readSysctlInt("hw.perflevel\(level).logicalcpu") else {
                return nil
            }
            let name = MacSystemMonitorCollector.readSysctlString("hw.perflevel\(level).name") ?? ""
            return PerformanceLevel(name: name, logicalCPUCount: cpus)
        }
    }

    /// Empty on Macs without a device tree, such as Intel Macs.
    private static func readClusterTypes() -> [Int: String] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [:] }
        defer { IOObjectRelease(cpus) }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }

        var clusterTypes: [Int: String] = [:]
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            if let index = property("logical-cpu-id", of: entry) as? NSNumber,
               let data = property("cluster-type", of: entry) as? Data,
               let letter = String(bytes: data.prefix { $0 != 0 }, encoding: .utf8) {
                clusterTypes[index.intValue] = letter
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return clusterTypes
    }

    private static func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
