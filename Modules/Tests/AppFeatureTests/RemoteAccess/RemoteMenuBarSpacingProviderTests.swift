import ComposableArchitecture
import Foundation
import MenuBarSpacing
import RemoteCore
import Testing
@testable import AppFeature

/// Uses an in-memory client only: no preference is written and no app is quit or opened.
@MainActor
struct RemoteMenuBarSpacingProviderTests {
    private let mac = FakeMac()
    private let host = UUID()

    // MARK: Snapshot

    @Test func subscribingRegistersAHostAndListsTheApps() async throws {
        let (store, provider) = make()
        #expect(store.hosts.isEmpty)
        let snapshot = try await scanned(provider)
        #expect(store.hosts.count == 1)
        #expect(snapshot.spacing == 10)
        #expect(snapshot.ownAppIsPending)
        #expect(snapshot.isApplying == false)
        #expect(snapshot.apps == [
            .init(id: "craft|2|20", name: "Craft", hasDockIcon: true, isPending: true),
            .init(id: "stats|3|30", name: "Stats", hasDockIcon: false, isPending: false),
        ])
    }

    /// The default must not flash up as if it were the Mac's own value.
    @Test func nothingIsSentOrAcceptedBeforeTheSpacingIsKnown() async throws {
        let (store, provider) = make()
        for command in [RemoteMenuBarSpacingCommand.setSpacing(8), .reset, .refreshApps] {
            #expect(throws: RemoteProtocolError.self) { try provider.perform(command) }
        }
        var iterator = provider.snapshots(hostID: host).makeAsyncIterator()
        #expect(await iterator.next()?.spacing == 10)
        #expect(store.isLoaded)
        #expect(mac.saved.isEmpty)
    }

    @Test func unchangedStateIsSentOnce() async throws {
        let (_, provider) = make()
        let received = TestMutex<[RemoteMenuBarSpacingSnapshot]>([])
        let stream = provider.snapshots(hostID: host)
        let reader = Task { for await snapshot in stream { received.withLock { $0.append(snapshot) } } }
        defer { reader.cancel() }
        await wait { received.withLock { $0.last?.appsStatus == .complete } }
        let count = received.withLock { $0.count }
        try await Task.sleep(for: .milliseconds(100))
        #expect(received.withLock { $0.count } == count)

        _ = try provider.perform(.setSpacing(4))
        await wait { received.withLock { $0.last?.spacing == 4 } }
        let revisions = received.withLock { $0.map(\.revision) }
        #expect(revisions == Array(Set(revisions)).sorted())
    }

    @Test func endingTheStreamReleasesTheHost() async throws {
        let (store, provider) = make()
        for await _ in provider.snapshots(hostID: host) { break }
        await wait { store.hosts.isEmpty }
    }

    @Test(arguments: [
        (MenuBarSpacingOwners.Status.notScanned, RemoteMenuBarSpacingSnapshot.AppsStatus.notScanned),
        (.needsAccessibility, .needsAccessibility), (.complete, .complete), (.incomplete, .incomplete),
    ])
    func statusIsPassedOn(status: MenuBarSpacingOwners.Status, expected: RemoteMenuBarSpacingSnapshot.AppsStatus) {
        var state = MenuBarSpacingFeature.State()
        state.owners.status = status
        #expect(make(state).provider.currentSnapshot().appsStatus == expected)
    }

    /// The end of an old stream arrives late; it must not unregister the new one.
    @Test func everyStreamRegistersItsOwnHost() async throws {
        let (store, provider) = make()
        var first: AsyncStream<RemoteMenuBarSpacingSnapshot>? = provider.snapshots(hostID: host)
        let second = provider.snapshots(hostID: host)
        let reader = Task { for await _ in second {} }
        defer { reader.cancel() }
        await wait { store.hosts.count == 2 }
        let old = Task { [stream = first!] in for await _ in stream {} }
        first = nil
        old.cancel()
        await wait { store.hosts.count == 1 }
        try await Task.sleep(for: .milliseconds(50))
        #expect(store.hosts.count == 1)
    }

    // MARK: Apps the phone must not restart

    @Test(arguments: ["com.wireguard.macos", "org.openvpn.client.app", "net.mullvad.vpn"])
    func everyVPNAppIsWithheld(bundleID: String) async throws {
        mac.owners.withLock {
            $0.apps.append(.init(id: "\(bundleID)|5|50", bundleID: bundleID, name: "Tunnel", hasDockIcon: false,
                                 isPending: true, needsCare: true))
        }
        let (_, provider) = make()
        let snapshot = try await scanned(provider)
        #expect(snapshot.apps.map(\.name) == ["Craft", "Stats"])
        #expect(snapshot.manualNames == ["Tunnel"])
    }

    @Test func theCareMarkIsPassedOn() async throws {
        mac.owners.withLock {
            $0.apps.append(.init(id: "com.docker.docker|5|50", bundleID: "com.docker.docker", name: "Docker",
                                 hasDockIcon: false, isPending: true, needsCare: true))
        }
        let (_, provider) = make()
        let snapshot = try await scanned(provider)
        #expect(snapshot.apps.map(\.needsCare) == [false, false, true])
    }

    // MARK: Tailscale

    @Test(arguments: ["io.tailscale.ipn.macsys", "io.tailscale.ipn.macos"])
    func tailscaleIsNamedButNotOffered(bundleID: String) async throws {
        mac.owners.withLock {
            $0.apps.append(.init(id: "\(bundleID)|5|50", bundleID: bundleID, name: "Tailscale", hasDockIcon: false, isPending: true))
            $0.manualNames = ["Helper", "Zebra"]
        }
        let (_, provider) = make()
        let snapshot = try await scanned(provider)
        #expect(snapshot.apps.map(\.name) == ["Craft", "Stats"])
        #expect(snapshot.manualNames == ["Helper", "Tailscale", "Zebra"])

        #expect(throws: RemoteProtocolError.self) { try provider.perform(.apply(appIDs: ["\(bundleID)|5|50"])) }
        _ = try provider.perform(.apply(appIDs: ["\(bundleID)|5|50", "craft|2|20"]))
        await wait { mac.applied.isEmpty == false }
        #expect(mac.applied == [["craft|2|20"]])
    }

    // MARK: Spacing

    @Test(arguments: [-1, 25, Int.max, Int.min])
    func aSpacingOutsideTheRangeIsRefused(spacing: Int) async throws {
        let (store, provider) = make()
        _ = try await scanned(provider)
        #expect(throws: RemoteProtocolError.self) { try provider.perform(.setSpacing(spacing)) }
        #expect(store.spacing == 10)
    }

    @Test(arguments: [(RemoteMenuBarSpacingCommand.setSpacing(0), 0), (.setSpacing(24), 24), (.reset, 16)])
    func theSpacingIsSaved(command: RemoteMenuBarSpacingCommand, spacing: Int) async throws {
        let (_, provider) = make()
        let before = try await scanned(provider)
        let reply = try provider.perform(command)
        #expect(reply.spacing == spacing)
        #expect(reply.revision > before.revision)
        await wait { mac.saved == [spacing] }
    }

    @Test func refreshLooksForAppsAgain() async throws {
        let (_, provider) = make()
        _ = try await scanned(provider)
        let scans = mac.scans.withLock { $0 }
        _ = try provider.perform(.refreshApps)
        await wait { mac.scans.withLock { $0 } == scans + 1 }
        #expect(mac.permissionRequests.withLock { $0 } == 0)
    }

    // MARK: Updating

    @Test(arguments: [RemoteMenuBarSpacingCommand.setSpacing(4), .reset, .refreshApps])
    func theReplySaysTheListIsUpdatingUntilItIsScannedAgain(command: RemoteMenuBarSpacingCommand) async throws {
        let (store, provider) = make()
        #expect(try await scanned(provider).isUpdatingApps == false)
        let scans = mac.scans.withLock { $0 }
        #expect(try provider.perform(command).isUpdatingApps)
        #expect(throws: RemoteProtocolError.self) { try provider.perform(.apply(appIDs: ["craft|2|20"])) }
        await wait {
            // No gap between saving and scanning: it may only end once the new scan has run.
            if provider.currentSnapshot().isUpdatingApps { return false }
            #expect(mac.scans.withLock { $0 } == scans + 1)
            return true
        }
        #expect(mac.applied.isEmpty)
        #expect(store.isApplying == false)
        _ = try provider.perform(.apply(appIDs: ["craft|2|20"]))
        await wait { mac.applied.count == 1 }
    }

    @Test func aFailedSaveIsReportedAndEndsTheUpdate() async throws {
        let (_, provider) = make()
        _ = try await scanned(provider)
        mac.failsSaving.withLock { $0 = true }
        _ = try provider.perform(.setSpacing(4))
        await wait { provider.currentSnapshot().isUpdatingApps == false }
        #expect(provider.currentSnapshot().saveFailed)
        #expect(provider.currentSnapshot().spacing == 10)

        mac.failsSaving.withLock { $0 = false }
        _ = try provider.perform(.setSpacing(6))
        await wait { provider.currentSnapshot().isUpdatingApps == false }
        #expect(provider.currentSnapshot().saveFailed == false)
    }

    @Test(arguments: [MenuBarSpacingOwners.Status.needsAccessibility, .incomplete])
    func anUnusableScanStillEndsTheUpdate(status: MenuBarSpacingOwners.Status) async throws {
        let (_, provider) = make()
        _ = try await scanned(provider)
        mac.owners.withLock { $0 = .init(status: status) }
        _ = try provider.perform(.setSpacing(4))
        await wait { provider.currentSnapshot().isUpdatingApps == false }
    }

    // MARK: Publishing after a command

    /// The client finishes long before the next poll and finds the same data again.
    @Test(arguments: [RemoteMenuBarSpacingCommand.refreshApps, .setSpacing(10), .reset])
    func anInstantCommandStillPublishesUpdatingThenSettled(command: RemoteMenuBarSpacingCommand) async throws {
        let (_, provider) = make(pollInterval: .milliseconds(100))
        let peer = Peer(provider)
        defer { peer.reader.cancel() }
        await wait { peer.isSettled }
        for _ in 0..<2 {
            let seen = peer.snapshots.count
            #expect(try provider.perform(command).isUpdatingApps)
            await wait { peer.wentThroughAnUpdate(after: seen) }
        }
    }

    @Test func everyPeerSeesTheUpdateAnotherOneAskedFor() async throws {
        let (_, provider) = make(pollInterval: .milliseconds(100))
        let peers = [Peer(provider), Peer(provider)]
        defer { peers.forEach { $0.reader.cancel() } }
        await wait { peers.allSatisfy(\.isSettled) }
        let seen = peers.map(\.snapshots.count)
        _ = try provider.perform(.refreshApps)
        await wait { zip(peers, seen).allSatisfy { $0.wentThroughAnUpdate(after: $1) } }
    }

    @Test func aRefreshBehindARunningScanRepliesUpdating() async throws {
        let (_, provider) = make()
        _ = try await scanned(provider)
        _ = try provider.perform(.refreshApps)
        #expect(try provider.perform(.refreshApps).isUpdatingApps)
        await wait { provider.currentSnapshot().isUpdatingApps == false }
    }

    // MARK: Apply

    @Test func applyPassesOnOnlyListedAppsOnce() async throws {
        let (_, provider) = make()
        _ = try await scanned(provider)
        for ids in [[], ["unknown|9|90"], Array(repeating: "craft|2|20", count: 65)] {
            #expect(throws: RemoteProtocolError.self) { try provider.perform(.apply(appIDs: ids)) }
        }
        let reply = try provider.perform(.apply(appIDs: ["craft|2|20", "unknown|9|90", "craft|2|20"]))
        #expect(reply.isApplying)
        #expect(reply.total == 1)
        await wait { mac.applied.isEmpty == false }
        #expect(mac.applied == [["craft|2|20"]])
    }

    @Test func aRunBlocksEveryOtherChange() async throws {
        let (_, provider) = make()
        _ = try await scanned(provider)
        _ = try provider.perform(.apply(appIDs: ["craft|2|20"]))
        await wait { mac.applied.count == 1 }

        #expect(throws: RemoteProtocolError.self) { try provider.perform(.apply(appIDs: ["stats|3|30"])) }
        // The answer takes the phone's slider back to what the Mac has.
        #expect(try provider.perform(.setSpacing(3)).spacing == 10)
        #expect(try provider.perform(.reset).spacing == 10)
        #expect(mac.applied == [["craft|2|20"]])
        #expect(mac.saved.isEmpty)
    }

    /// The restarted app has a new id, so the old command names nothing any more.
    @Test func repeatingAFinishedCommandDoesNothing() async throws {
        let (store, provider) = make()
        // The phone keeps watching, so the store looks for apps again after the run.
        let stream = provider.snapshots(hostID: host)
        let reader = Task { for await _ in stream {} }
        defer { reader.cancel() }
        await wait { store.owners.status == .complete }
        _ = try provider.perform(.apply(appIDs: ["craft|2|20"]))
        await wait { mac.applied.count == 1 }
        mac.owners.withLock { $0.apps[0] = FakeMac.app("craft|7|70", "Craft", isPending: false) }
        mac.finishRun(["craft|2|20": .reopened])
        await wait { store.owners.apps.first?.id == "craft|7|70" }

        #expect(throws: RemoteProtocolError.self) { try provider.perform(.apply(appIDs: ["craft|2|20"])) }
        #expect(mac.applied.count == 1)
    }

    @Test func aRunReportsProgressAndProblemsByName() async throws {
        let (store, provider) = make()
        _ = try await scanned(provider)
        _ = try provider.perform(.apply(appIDs: ["craft|2|20", "stats|3|30"]))
        await wait { mac.applied.count == 1 }
        mac.report(.init(total: 2, results: ["stats|3|30": .couldNotReopen]))
        await wait { store.report?.results.count == 1 }
        let during = provider.currentSnapshot()
        #expect(during.isApplying)
        #expect(during.completed == 1)
        #expect(during.total == 2)
        #expect(during.problems == ["Stats"])

        mac.finishRun(["stats|3|30": .couldNotReopen, "craft|2|20": .stillRunning])
        await wait { store.isApplying == false }
        #expect(provider.currentSnapshot().problems == ["Craft", "Stats"])
    }

    @Test(arguments: [MenuBarSpacingResult.reopened, .skipped])
    func otherResultsAreNoProblem(result: MenuBarSpacingResult) {
        var state = MenuBarSpacingFeature.State()
        state.report = .init(total: 1, results: ["craft|2|20": result], isFinished: true)
        state.reportNames = ["craft|2|20": "Craft"]
        let snapshot = make(state).provider.currentSnapshot()
        #expect(snapshot.completed == 1)
        #expect(snapshot.problems.isEmpty)
    }

    @Test func aRunContinuesAfterThePhoneIsGone() async throws {
        let (store, provider) = make()
        let stream = provider.snapshots(hostID: host)
        let reader = Task { for await _ in stream {} }
        await wait { store.owners.status == .complete }
        _ = try provider.perform(.apply(appIDs: ["craft|2|20"]))
        await wait { mac.applied.count == 1 }
        reader.cancel()
        await wait { store.hosts.isEmpty }
        #expect(store.isApplying)
        #expect(mac.runWasCancelled.withLock { $0 } == false)

        mac.finishRun(["craft|2|20": .reopened])
        await wait { store.isApplying == false }
        #expect(store.report?.results == ["craft|2|20": .reopened])
    }

    @Test func noCommandRelaunchesOnlySwitchOrAsksForPermission() async throws {
        let (store, provider) = make()
        _ = try await scanned(provider)
        for command in [RemoteMenuBarSpacingCommand.setSpacing(5), .reset, .refreshApps] {
            _ = try provider.perform(command)
        }
        await wait { provider.currentSnapshot().isUpdatingApps == false }
        _ = try provider.perform(.apply(appIDs: ["craft|2|20"]))
        await wait { mac.applied.count == 1 }
        mac.finishRun(["craft|2|20": .reopened])
        await wait { store.isApplying == false }
        #expect(store.isConfirmingRelaunch == false)
        #expect(mac.relaunches.withLock { $0 } == 0)
        #expect(mac.permissionRequests.withLock { $0 } == 0)
    }

    // MARK: Helpers

    private func make(
        _ state: MenuBarSpacingFeature.State = .init(), pollInterval: Duration = .milliseconds(10)
    ) -> (store: StoreOf<MenuBarSpacingFeature>, provider: RemoteMenuBarSpacingProvider) {
        let store = Store(initialState: state) { MenuBarSpacingFeature() } withDependencies: {
            $0.menuBarSpacingClient = mac.client
            $0.continuousClock = ContinuousClock()
        }
        return (store, RemoteMenuBarSpacingProvider(store: store, pollInterval: pollInterval))
    }

    /// Subscribes until the apps are listed. The host leaves again, but the store keeps what it found.
    private func scanned(_ provider: RemoteMenuBarSpacingProvider) async throws -> RemoteMenuBarSpacingSnapshot {
        for await snapshot in provider.snapshots(hostID: host) where snapshot.appsStatus == .complete { return snapshot }
        throw CancellationError()
    }

    private func wait(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while condition() == false {
            guard ContinuousClock.now < deadline else {
                Issue.record("Condition not met", sourceLocation: sourceLocation)
                return
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

/// A subscribed phone that keeps everything it was sent.
@MainActor
private final class Peer {
    private(set) var snapshots: [RemoteMenuBarSpacingSnapshot] = []
    private(set) var reader = Task<Void, Never> {}

    init(_ provider: RemoteMenuBarSpacingProvider) {
        let stream = provider.snapshots(hostID: UUID())
        reader = Task { [weak self] in
            for await snapshot in stream { self?.snapshots.append(snapshot) }
        }
    }

    var isSettled: Bool { snapshots.last?.appsStatus == .complete && snapshots.last?.isUpdatingApps == false }

    /// What the phone waits for: updating, then a settled list.
    func wentThroughAnUpdate(after count: Int) -> Bool {
        isSettled && snapshots.dropFirst(count).contains(where: \.isUpdatingApps)
    }
}

private final class FakeMac: Sendable {
    let owners = TestMutex(MenuBarSpacingOwners(status: .complete, apps: [
        app("craft|2|20", "Craft", hasDockIcon: true), app("stats|3|30", "Stats", isPending: false),
    ]))
    let scans = TestMutex(0)
    let relaunches = TestMutex(0)
    let permissionRequests = TestMutex(0)
    let runWasCancelled = TestMutex(false)
    let failsSaving = TestMutex(false)
    private let saves = TestMutex<[Int]>([])
    private let runs = TestMutex<[[String]]>([])
    private let run = TestMutex<AsyncStream<MenuBarSpacingReport>.Continuation?>(nil)

    var saved: [Int] { saves.withLock { $0 } }
    var applied: [[String]] { runs.withLock { $0 } }

    func report(_ report: MenuBarSpacingReport) { _ = run.withLock { $0?.yield(report) } }

    func finishRun(_ results: [String: MenuBarSpacingResult]) {
        report(.init(total: results.count, results: results, isFinished: true))
        run.withLock { $0?.finish() }
    }

    static func app(_ id: String, _ name: String, hasDockIcon: Bool = false, isPending: Bool = true) -> MenuBarSpacingApp {
        .init(id: id, bundleID: "com.example.\(name)", name: name, hasDockIcon: hasDockIcon, isPending: isPending)
    }

    var client: MenuBarSpacingClient {
        MenuBarSpacingClient(
            load: { [self] in .init(spacing: saved.last ?? 10, ownAppIsPending: true) },
            save: { [self] value in
                if failsSaving.withLock({ $0 }) { throw CancellationError() }
                saves.withLock { $0.append(value) }
                return .init(spacing: value, ownAppIsPending: true)
            },
            scan: { [self] in
                scans.withLock { $0 += 1 }
                return owners.withLock { $0 }
            },
            apply: { [self] ids in
                let (stream, continuation) = AsyncStream.makeStream(of: MenuBarSpacingReport.self)
                continuation.onTermination = { [self] in
                    if case .cancelled = $0 { runWasCancelled.withLock { $0 = true } }
                }
                run.withLock { $0 = continuation }
                runs.withLock { $0.append(ids) }
                return stream
            },
            relaunchOwnApp: { [self] in
                relaunches.withLock { $0 += 1 }
                return false
            },
            openPermissionSettings: { [self] in permissionRequests.withLock { $0 += 1 } }
        )
    }
}
