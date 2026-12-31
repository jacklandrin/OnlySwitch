import AppKit
import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

@MainActor
struct SystemMonitorStatusItemControllerTests {
    @Test
    func updatingTheNativeItemSetsImageLengthAndTextWithoutCustomSubviews() throws {
        _ = NSApplication.shared
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        let originalSubviews = button.subviews.map(ObjectIdentifier.init)
        let handle = AppKitSystemMonitorStatusItem(item: item)
        let initial = SystemMonitorStatusItemController.presentation(metrics: [.cpu, .network], snapshot: nil)
        let updated = SystemMonitorStatusItemController.presentation(
            metrics: [.cpu, .network],
            snapshot: .init(timestamp: Date(timeIntervalSince1970: 1), cpuUsage: .available(0.42))
        )

        handle.update(initial)
        let initialImage = try #require(button.image?.tiffRepresentation)
        #expect(item.length == initial.width)
        handle.update(updated)

        let updatedImage = try #require(button.image?.tiffRepresentation)
        #expect(updatedImage != initialImage)
        #expect(item.length == updated.width)
        #expect(button.subviews.map(ObjectIdentifier.init) == originalSubviews)
        #expect(button.toolTip == updated.toolTip)
        #expect(button.accessibilityLabel() == updated.accessibilityLabel)
    }

    /// The outside-click monitors leave these presses to the item.
    @Test
    func onlyPressesOnTheShownItemBelongToIt() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(factory: factory, client: .finished, hasInternalBattery: { false })
        #expect(controller.contains(CGPoint(x: 150, y: 910)) == false)
        controller.apply(.init(menuBarMetrics: [.cpu]))
        #expect(controller.contains(CGPoint(x: 150, y: 910)))
        #expect(controller.contains(CGPoint(x: 90, y: 910)) == false)
        controller.apply(.init(menuBarMetrics: []))
        #expect(controller.contains(CGPoint(x: 150, y: 910)) == false)
    }

    @Test(arguments: [true, false])
    func batterySegmentNeedsABattery(hasBattery: Bool) {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory, client: .finished, hasInternalBattery: { hasBattery }
        )
        controller.apply(.init(menuBarMetrics: [.cpu, .battery]))
        #expect(factory.handle.metrics == (hasBattery ? [.cpu, .battery] : [.cpu]))
    }

    @Test
    func batteryOnlyWithoutABatteryCreatesNoItem() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory, client: .finished, hasInternalBattery: { false }
        )
        controller.apply(.init(menuBarMetrics: [.battery]))
        #expect(factory.creationCount == 0)
    }

    @Test
    func switchingToBatteryOnlyWithoutABatteryRemovesTheItem() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory, client: .finished, hasInternalBattery: { false }
        )
        controller.apply(.init(menuBarMetrics: [.cpu, .battery]))
        controller.apply(.init(menuBarMetrics: [.battery]))
        #expect(factory.creationCount == 1)
        #expect(factory.handle.removeCount == 1)
    }

    @Test
    func sixMetricsShareOneItem() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory, client: .finished, hasInternalBattery: { true }
        )

        controller.apply(.init(menuBarMetrics: Set(SystemMonitorMetric.allCases)))

        #expect(factory.creationCount == 1)
        #expect(factory.handle.metrics == SystemMonitorMetric.allCases)
    }

    @Test
    func changingMetricsReusesTheItemAndMatchesAColdLaunch() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(factory: factory, client: .finished)
        controller.apply(.init(menuBarMetrics: [.cpu, .network]))

        controller.apply(.init(menuBarMetrics: [.memory, .network]))

        let coldFactory = RecordingSystemMonitorStatusItemFactory()
        let coldController = SystemMonitorStatusItemController(factory: coldFactory, client: .finished)
        coldController.apply(.init(menuBarMetrics: [.network, .memory]))

        #expect(factory.creationCount == 1)
        #expect(factory.handle.removeCount == 0)
        #expect(factory.handle.metrics == [.memory, .network])
        #expect(factory.handle.presentation == coldFactory.handle.presentation)
    }

    @Test
    func changingMetricsKeepsTheLatestReadings() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(factory: factory, client: .finished)
        controller.apply(.init(menuBarMetrics: [.cpu]))
        controller.receive(.init(timestamp: Date(timeIntervalSince1970: 1), cpuUsage: .available(0.42)))

        controller.apply(.init(menuBarMetrics: [.cpu, .gpu]))

        #expect(factory.handle.presentation?.segments.map(\.content) == [
            .value(label: "CPU", value: "42%"),
            .value(label: "GPU", value: "—"),
        ])
    }

    @Test
    func disablingEveryMetricRemovesTheItemAndEnablingCreatesANewOne() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        var clickCount = 0
        let controller = SystemMonitorStatusItemController(
            factory: factory, client: .finished, onClick: { clickCount += 1 }
        )
        controller.apply(.init(menuBarMetrics: [.cpu, .disk]))

        controller.apply(.init(menuBarMetrics: []))
        #expect(factory.creationCount == 1)
        #expect(factory.handle.removeCount == 1)

        controller.apply(.init(menuBarMetrics: [.disk]))
        #expect(factory.creationCount == 2)
        #expect(factory.handle.removeCount == 1)
        #expect(factory.handle.metrics == [.disk])
        factory.handle.click()
        #expect(clickCount == 1)
    }

    @Test
    func snapshotUpdatesEveryEnabledMetricInTheSameItem() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory, client: .finished, hasInternalBattery: { true }
        )
        controller.apply(.init(menuBarMetrics: Set(SystemMonitorMetric.allCases)))

        controller.receive(
            SystemMonitorSnapshot(
                timestamp: Date(timeIntervalSince1970: 1),
                cpuUsage: .available(0.179),
                gpuUsage: .available(0.006),
                memory: .available(.init(totalBytes: 10_000, usedBytes: 1_536)),
                disks: [.init(id: "disk", name: "Macintosh HD", totalBytes: 100, usedBytes: 666)],
                network: .available(.init(
                    totalDownloadedBytes: 0,
                    totalUploadedBytes: 0,
                    downloadBytesPerSecond: 1_536,
                    uploadBytesPerSecond: 4_710
                )),
                battery: .available(.init(charge: 0.8, state: .charging))
            )
        )

        #expect(factory.creationCount == 1)
        #expect(factory.handle.presentation?.segments.map(\.content) == [
            .value(label: "CPU", value: "18%"),
            .value(label: "GPU", value: "1%"),
            .value(label: "MEM", value: "15%"),
            .value(label: "SSD", value: "100%"),
            .network(upload: "5K", download: "2K"),
            .value(label: "BAT", value: "80%"),
        ])
        #expect(SystemMonitorFormatter.rate(bytesPerSecond: 1_536) == "1.5 KB/s")
    }

    @Test
    func clickingTheItemInvokesTheSharedPopoverAction() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        var clickCount = 0
        let controller = SystemMonitorStatusItemController(
            factory: factory,
            client: .finished,
            onClick: { clickCount += 1 }
        )
        controller.apply(.init(menuBarMetrics: [.cpu]))

        factory.handle.click()

        #expect(clickCount == 1)
    }

    @Test
    func deinitializingControllerRemovesTheItem() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        var controller: SystemMonitorStatusItemController? = SystemMonitorStatusItemController(
            factory: factory,
            client: .finished
        )
        controller?.apply(.init(menuBarMetrics: [.cpu, .disk]))

        controller = nil

        #expect(factory.creationCount == 1)
        #expect(factory.handle.removeCount == 1)
    }

    @Test
    func changingEnabledMetricsRestartsUpstreamWithTheNewMetricSet() async {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let clients = RecordingMonitorClientFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory,
            clientFactory: clients.makeClient(refreshInterval:metrics:)
        )

        controller.apply(.init(menuBarMetrics: [.cpu]))
        for _ in 0..<10 where clients.streamStartCount == 0 {
            await Task.yield()
        }
        controller.apply(.init(menuBarMetrics: [.cpu, .network]))
        for _ in 0..<10 where clients.streamStartCount < 2 || clients.terminationCount == 0 {
            await Task.yield()
        }

        #expect(clients.requestedRequests == [
            .init(interval: 1, metrics: [.cpu]),
            .init(interval: 1, metrics: [.cpu, .network])
        ])
        #expect(clients.streamStartCount == 2)
        #expect(clients.terminationCount == 1)
    }

    @Test
    func reapplyingTheSameMetricSetDoesNotRestartUpstream() async {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let clients = RecordingMonitorClientFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory,
            clientFactory: clients.makeClient(refreshInterval:metrics:)
        )

        controller.apply(.init(menuBarMetrics: [.cpu, .network]))
        for _ in 0..<10 where clients.streamStartCount == 0 {
            await Task.yield()
        }
        controller.apply(.init(menuBarMetrics: [.network, .cpu]))
        await Task.yield()

        #expect(clients.requestedRequests == [.init(interval: 1, metrics: [.cpu, .network])])
        #expect(clients.streamStartCount == 1)
        #expect(clients.terminationCount == 0)
    }

    @Test
    func disablingTheLastIndicatorCancelsTheUpstream() async {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let clients = RecordingMonitorClientFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory,
            clientFactory: clients.makeClient(refreshInterval:metrics:)
        )

        controller.apply(.init(menuBarMetrics: [.cpu]))
        for _ in 0..<10 where clients.streamStartCount == 0 {
            await Task.yield()
        }

        controller.apply(.init(menuBarMetrics: []))
        for _ in 0..<10 where clients.terminationCount == 0 {
            await Task.yield()
        }

        #expect(clients.terminationCount == 1)
    }

    @Test
    func changingRefreshIntervalRestartsTheUpstreamWithTheNewInterval() async {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let clients = RecordingMonitorClientFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory,
            clientFactory: clients.makeClient(refreshInterval:metrics:)
        )

        controller.apply(.init(menuBarMetrics: [.cpu], refreshInterval: 1))
        for _ in 0..<10 where clients.streamStartCount == 0 {
            await Task.yield()
        }
        controller.apply(.init(menuBarMetrics: [.cpu], refreshInterval: 2))
        for _ in 0..<10 where clients.streamStartCount < 2 {
            await Task.yield()
        }

        #expect(clients.requestedRequests == [
            .init(interval: 1, metrics: [.cpu]),
            .init(interval: 2, metrics: [.cpu])
        ])
        #expect(clients.streamStartCount == 2)
        #expect(clients.terminationCount == 1)
    }

    /// An item the user dragged out of the menu bar comes back when the metrics are chosen again.
    @Test func changingMetricsShowsTheItemAgain() {
        let factory = RecordingSystemMonitorStatusItemFactory()
        let controller = SystemMonitorStatusItemController(
            factory: factory, client: .finished, hasInternalBattery: { false }
        )
        controller.apply(.init(menuBarMetrics: [.cpu]))
        let count = factory.handle.restoreCount
        controller.apply(.init(menuBarMetrics: [.cpu]))
        #expect(factory.handle.restoreCount == count)
        controller.apply(.init(menuBarMetrics: [.cpu, .memory]))
        #expect(factory.handle.restoreCount == count + 1)
    }
}

/// Always returns the same handle, so its counters cover every creation.
@MainActor
private final class RecordingSystemMonitorStatusItemFactory: SystemMonitorStatusItemFactory {
    let handle = RecordingSystemMonitorStatusItem()
    private(set) var creationCount = 0

    func makeStatusItem() -> any SystemMonitorStatusItemHandle {
        creationCount += 1
        return handle
    }
}

@MainActor
private final class RecordingSystemMonitorStatusItem: SystemMonitorStatusItemHandle {
    private(set) var presentation: SystemMonitorStatusItemPresentation?
    private(set) var removeCount = 0
    private(set) var restoreCount = 0

    var screenFrame: CGRect? = CGRect(x: 100, y: 900, width: 212, height: 24)

    func restoreVisibility() { restoreCount += 1 }
    private var action: (@MainActor () -> Void)?

    var metrics: [SystemMonitorMetric]? {
        presentation?.segments.map(\.metric)
    }

    func update(_ presentation: SystemMonitorStatusItemPresentation) {
        self.presentation = presentation
    }

    func setAction(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    func remove() {
        removeCount += 1
        action = nil
    }

    func click() {
        action?()
    }
}

private extension SystemMonitorClient {
    static let finished = Self {
        AsyncThrowingStream { continuation in
            continuation.finish()
        }
    }
}

private final class RecordingMonitorClientFactory: @unchecked Sendable {
    struct SamplingRequest: Equatable {
        let interval: TimeInterval
        let metrics: Set<SystemMonitorMetric>
    }

    private let lock = NSLock()
    private var requests: [SamplingRequest] = []
    private var starts = 0
    private var terminations = 0

    var requestedRequests: [SamplingRequest] {
        lock.withLock { requests }
    }

    var streamStartCount: Int {
        lock.withLock { starts }
    }

    var terminationCount: Int {
        lock.withLock { terminations }
    }

    func makeClient(
        refreshInterval: TimeInterval,
        metrics: Set<SystemMonitorMetric>
    ) -> SystemMonitorClient {
        lock.withLock { requests.append(.init(interval: refreshInterval, metrics: metrics)) }
        return SystemMonitorClient { [weak self] in
            guard let self else {
                return AsyncThrowingStream { $0.finish() }
            }
            self.lock.withLock { self.starts += 1 }
            return AsyncThrowingStream { continuation in
                continuation.onTermination = { [weak self] _ in
                    guard let self else { return }
                    self.lock.withLock { self.terminations += 1 }
                }
            }
        }
    }
}
