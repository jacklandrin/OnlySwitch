import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

struct CPUCoreTopologyTests {
    private static let hasSeveralCoreTypesOnHardware =
        (MacSystemMonitorCollector.readSysctlInt("hw.nperflevels") ?? 0) > 1
            && MacSystemMonitorCollector.readSysctlInt("kern.hv_vmm_present") != 1

    @Test(.enabled(if: hasSeveralCoreTypesOnHardware))
    func liveTopologyRecognisesTheCoreTypesOfThisMac() {
        let cpuCount = ProcessInfo.processInfo.activeProcessorCount
        let groups = CPUCoreTopology.live(cpuCount: cpuCount).groups

        #expect(groups.count > 1)
        #expect(groups.allSatisfy { $0.kind != .unknown })
    }

    typealias Level = CPUCoreTopology.PerformanceLevel

    struct Mismatch: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var cpuCount = 4
        var levels = [Level(name: "Performance", logicalCPUCount: 2), Level(name: "Efficiency", logicalCPUCount: 2)]
        var clusterTypes = [0: "E", 1: "E", 2: "P", 3: "P"]
    }

    @Test
    func m4MaxListsPerformanceCoresBeforeTheLowerNumberedEfficiencyCores() {
        let topology = CPUCoreTopology.make(
            cpuCount: 16,
            levels: [.init(name: "Performance", logicalCPUCount: 12), .init(name: "Efficiency", logicalCPUCount: 4)],
            clusterTypes: Dictionary(uniqueKeysWithValues: (0 ..< 16).map { ($0, $0 < 4 ? "E" : "P") })
        )

        #expect(topology.groups == [
            .init(kind: .performance, cpuIndices: Array(4 ..< 16)),
            .init(kind: .efficiency, cpuIndices: Array(0 ..< 4))
        ])
    }

    @Test
    func threeLevelsPairWithLettersBySpeedEvenWhenClustersAreInterleaved() {
        let topology = CPUCoreTopology.make(
            cpuCount: 6,
            levels: [
                .init(name: "Super", logicalCPUCount: 1),
                .init(name: "Performance", logicalCPUCount: 3),
                .init(name: "Efficiency", logicalCPUCount: 2)
            ],
            clusterTypes: [0: "E", 1: "M", 2: "P", 3: "M", 4: "E", 5: "M"]
        )

        #expect(topology.groups == [
            .init(kind: .superCore, cpuIndices: [2]),
            .init(kind: .performance, cpuIndices: [1, 3, 5]),
            .init(kind: .efficiency, cpuIndices: [0, 4])
        ])
    }

    @Test
    func levelNameRatherThanClusterLetterDecidesTheKind() {
        let topology = CPUCoreTopology.make(
            cpuCount: 3,
            levels: [.init(name: "Super", logicalCPUCount: 1), .init(name: "Performance", logicalCPUCount: 2)],
            clusterTypes: [0: "M", 1: "M", 2: "P"]
        )

        #expect(topology.groups == [
            .init(kind: .superCore, cpuIndices: [2]),
            .init(kind: .performance, cpuIndices: [0, 1])
        ])
    }

    @Test(arguments: [
        ("Super", .superCore),
        ("PERFORMANCE", .performance),
        ("efficiency", .efficiency),
        ("Turbo", .unknown),
        ("", .unknown)
    ] as [(String, SystemMonitorCPUCoreGroup.Kind)])
    func singleLevelNeedsNoLettersAndUsesItsName(name: String, expected: SystemMonitorCPUCoreGroup.Kind) {
        let topology = CPUCoreTopology.make(
            cpuCount: 2,
            levels: [.init(name: name, logicalCPUCount: 2)],
            clusterTypes: [:]
        )

        #expect(topology.groups == [.init(kind: expected, cpuIndices: [0, 1])])
    }

    @Test(arguments: [
        Mismatch(testDescription: "no levels", levels: []),
        Mismatch(testDescription: "single level smaller than the CPU count",
                 levels: [.init(name: "Performance", logicalCPUCount: 3)]),
        Mismatch(testDescription: "no letters", clusterTypes: [:]),
        Mismatch(testDescription: "one letter missing", clusterTypes: [0: "E", 1: "E", 2: "P"]),
        Mismatch(testDescription: "unranked letter", clusterTypes: [0: "X", 1: "X", 2: "P", 3: "P"]),
        Mismatch(testDescription: "fewer letters than levels", clusterTypes: [0: "P", 1: "P", 2: "P", 3: "P"]),
        Mismatch(testDescription: "more letters than levels", clusterTypes: [0: "E", 1: "M", 2: "P", 3: "P"]),
        Mismatch(testDescription: "letter counts differ from the levels",
                 clusterTypes: [0: "E", 1: "P", 2: "P", 3: "P"]),
        Mismatch(testDescription: "levels do not add up to the CPU count", cpuCount: 5,
                 clusterTypes: [0: "E", 1: "E", 2: "P", 3: "P", 4: "P"])
    ])
    func mismatchFallsBackToOneUnknownGroup(_ mismatch: Mismatch) {
        let topology = CPUCoreTopology.make(
            cpuCount: mismatch.cpuCount,
            levels: mismatch.levels,
            clusterTypes: mismatch.clusterTypes
        )

        #expect(topology.groups == [.init(kind: .unknown, cpuIndices: Array(0 ..< mismatch.cpuCount))])
    }

    @Test
    func noCPUsMeansNoGroups() {
        #expect(CPUCoreTopology.make(cpuCount: 0, levels: [], clusterTypes: [:]).groups.isEmpty)
    }
}

struct CPUCoreUsageSamplerTests {
    private static let zero = CPUCoreTicks(user: 0, system: 0, idle: 0, nice: 0)

    @Test
    func usageCountsUserSystemAndNiceTicksSinceTheBaseline() {
        let usages = CPUCoreUsageSampler.usages(
            previous: [
                .init(user: 100, system: 200, idle: 300, nice: 400),
                .init(user: 5, system: 5, idle: 5, nice: 5)
            ],
            current: [
                .init(user: 110, system: 220, idle: 325, nice: 445),
                .init(user: 5, system: 5, idle: 15, nice: 5)
            ]
        )

        #expect(usages == [0.75, 0])
    }

    @Test
    func coreWithoutNewTicksIsIdleWithoutAffectingOthers() {
        let stopped = CPUCoreTicks(user: 7, system: 7, idle: 7, nice: 7)
        let usages = CPUCoreUsageSampler.usages(
            previous: [stopped, Self.zero],
            current: [stopped, .init(user: 1, system: 0, idle: 0, nice: 0)]
        )

        #expect(usages == [0, 1])
    }

    @Test
    func wrappedCountersStillGiveTheRealDelta() {
        // Every counter passes UInt32.max: user +10, system +20, idle +25, nice +45.
        let usages = CPUCoreUsageSampler.usages(
            previous: [.init(user: .max - 4, system: .max - 9, idle: .max, nice: .max - 19)],
            current: [.init(user: 5, system: 10, idle: 24, nice: 25)]
        )

        #expect(usages == [0.75])
    }

    @Test
    func sumOfLargeDeltasDoesNotOverflow() {
        let usages = CPUCoreUsageSampler.usages(
            previous: [Self.zero],
            current: [.init(user: .max, system: .max, idle: .max, nice: .max)]
        )

        #expect(usages == [0.75])
    }

    @Test(arguments: [
        (nil, 2),
        ([], 2),
        ([zero], 2),
        ([zero, zero, zero], 2),
        ([], 0),
        (nil, 0)
    ] as [([CPUCoreTicks]?, Int)])
    func usagesNeedAMatchingBaseline(previous: [CPUCoreTicks]?, currentCount: Int) {
        let current = Array(
            repeating: CPUCoreTicks(user: 1, system: 1, idle: 1, nice: 1),
            count: currentCount
        )

        #expect(CPUCoreUsageSampler.usages(previous: previous, current: current) == nil)
    }

    @Test
    func groupsPickUsagesByCPUIndexInTopologyOrder() {
        let topology = CPUCoreTopology(groups: [
            .init(kind: .performance, cpuIndices: [1, 3]),
            .init(kind: .efficiency, cpuIndices: [0, 2])
        ])

        #expect(CPUCoreUsageSampler.groups(usages: [0.1, 0.2, 0.3, 0.4], topology: topology) == [
            .init(kind: .performance, usages: [0.2, 0.4]),
            .init(kind: .efficiency, usages: [0.1, 0.3])
        ])
    }

    @Test(arguments: [
        [[0, 1]],
        [[0, 1], [2, 3]],
        [[0, 1], [1]],
        [[0, 1], [1, 2]],
        [[-1, 0, 1]],
        []
    ] as [[[Int]]])
    func groupsAreMissingUnlessIndicesCoverThreeCoresExactlyOnce(indices: [[Int]]) {
        let topology = CPUCoreTopology(groups: indices.map { .init(kind: .performance, cpuIndices: $0) })

        #expect(CPUCoreUsageSampler.groups(usages: [0.1, 0.2, 0.3], topology: topology) == nil)
    }

    @Test
    func groupsAreMissingWithoutAnyCores() {
        #expect(CPUCoreUsageSampler.groups(usages: [], topology: .init(groups: [])) == nil)
    }
}
