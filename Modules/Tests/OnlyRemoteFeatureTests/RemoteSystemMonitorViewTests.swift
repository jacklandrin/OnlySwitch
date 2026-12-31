import SwiftUI
import Testing
@testable import OnlyRemoteFeature
import RemoteCore

@MainActor
struct RemoteSystemMonitorViewTests {
    @Test func gpuPresentationListsRendererBeforeTilerWithMemory() throws {
        let presentation = try #require(RemoteSystemMonitorGPUPresentation(
            statistics: .init(rendererUsage: 0.25, tilerUsage: 0.5, memoryInUseBytes: 6_442_450_944)
        ))

        #expect(presentation.usageRows == [
            .init(kind: .renderer, fraction: 0.25),
            .init(kind: .tiler, fraction: 0.5),
        ])
        #expect(presentation.usageRows.map(\.id) == [.renderer, .tiler])
        #expect(presentation.memoryInUseBytes == 6_442_450_944)
    }

    @Test func gpuPresentationShowsOnlyAvailableReadings() throws {
        let tilerOnly = try #require(RemoteSystemMonitorGPUPresentation(statistics: .init(tilerUsage: 0)))
        #expect(tilerOnly.usageRows == [.init(kind: .tiler, fraction: 0)])
        #expect(tilerOnly.memoryInUseBytes == nil)

        let memoryOnly = try #require(RemoteSystemMonitorGPUPresentation(statistics: .init(memoryInUseBytes: 1_024)))
        #expect(memoryOnly.usageRows.isEmpty)
        #expect(memoryOnly.memoryInUseBytes == 1_024)
    }

    @Test func gpuPresentationClampsUsageAndDropsNonFiniteValues() throws {
        let clamped = try #require(RemoteSystemMonitorGPUPresentation(
            statistics: .init(rendererUsage: -0.25, tilerUsage: 1.25)
        ))
        #expect(clamped.usageRows.map(\.fraction) == [0, 1])

        let partlyFinite = try #require(RemoteSystemMonitorGPUPresentation(
            statistics: .init(rendererUsage: .nan, tilerUsage: 0.5)
        ))
        #expect(partlyFinite.usageRows == [.init(kind: .tiler, fraction: 0.5)])
    }

    @Test(arguments: [
        nil,
        SystemMonitorGPUStatistics(),
        SystemMonitorGPUStatistics(rendererUsage: .nan, tilerUsage: .infinity),
    ] as [SystemMonitorGPUStatistics?])
    func gpuPresentationIsAbsentWithoutDisplayableReadings(statistics: SystemMonitorGPUStatistics?) {
        #expect(RemoteSystemMonitorGPUPresentation(statistics: statistics) == nil)
    }

    @Test func cpuCoresPresentationKeepsGroupAndCoreOrder() throws {
        let presentation = try #require(RemoteSystemMonitorCPUCoresPresentation(groups: [
            .init(kind: .performance, usages: [0.75, 0.25]),
            .init(kind: .efficiency, usages: [0]),
        ]))

        #expect(presentation.groups == [
            .init(id: 0, kind: .performance, fractions: [0.75, 0.25], average: 0.5),
            .init(id: 1, kind: .efficiency, fractions: [0], average: 0),
        ])
    }

    @Test func cpuCoresPresentationClampsUsageAndKeepsNonFiniteCoresAsZero() throws {
        let presentation = try #require(RemoteSystemMonitorCPUCoresPresentation(groups: [
            .init(kind: .performance, usages: [-0.5, 1.5, .nan, .infinity]),
        ]))
        let group = try #require(presentation.groups.first)

        #expect(group.fractions == [0, 1, 0, 0])
        #expect(group.average == 0.25)
    }

    @Test func cpuCoresPresentationDropsEmptyGroups() throws {
        let presentation = try #require(RemoteSystemMonitorCPUCoresPresentation(groups: [
            .init(kind: .superCore, usages: []),
            .init(kind: .performance, usages: [0.5]),
        ]))

        #expect(presentation.groups.map(\.kind) == [.performance])
    }

    @Test(arguments: [
        nil,
        [],
        [SystemMonitorCPUCoreGroup(kind: .performance, usages: [])],
    ] as [[SystemMonitorCPUCoreGroup]?])
    func cpuCoresPresentationIsAbsentWithoutCores(groups: [SystemMonitorCPUCoreGroup]?) {
        #expect(RemoteSystemMonitorCPUCoresPresentation(groups: groups) == nil)
    }

    @Test func verticalTabBarKeepsPointerSizedTouchTargets() {
        #expect(RemotePageTabBar.itemSize >= 44)
        #expect(RemotePageTabBar.width == RemotePageTabBar.itemSize + RemotePageTabBar.padding * 2)
    }

    @Test func diskPresentationNeverIncludesTemperature() {
        let disk = SystemMonitorDisk(
            id: "root",
            name: "Macintosh HD",
            totalBytes: 1_000,
            usedBytes: 500,
            temperatureCelsius: .available(51)
        )

        let presentation = RemoteSystemMonitorDiskTile.diskPresentation(disk)

        #expect(presentation.name == "Macintosh HD")
        #expect(presentation.usage == 0.5)
        #expect(presentation.rows.map(\.title).contains("Temperature") == false)
    }

    /// A reading at 100% or 100 °C must not spill over its neighbour.
    @Test func changingReadingsReserveRoomForTheirWidestValue() {
        #expect(RemoteSystemMonitorFormat.widestPercentage == RemoteSystemMonitorFormat.percentage(1))
        #expect(RemoteSystemMonitorFormat.widestTemperature == RemoteSystemMonitorFormat.temperature(100))
        #expect(RemoteSystemMonitorFormat.widestGPUMemory == RemoteSystemMonitorFormat.memory(107_363_000_000))
        #expect(RemoteSystemMonitorFormat.widestGPUMemory.filter(\.isNumber).count == 4)
    }

    @Test func monitorChromeKeepsBottomInsetAndCardShadow() {
        #expect(RemotePageTabBar.contentBottomInset == 24)
        #expect(RemoteSystemMonitorCardSurface.lightModeShadowOpacity == 0.12)
    }
}
