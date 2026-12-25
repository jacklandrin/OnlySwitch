import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteAppFeatureCustomizeStatusUsageTests {
    private let studio = PairedMac(id: UUID(uuidString: "00000000-0000-0000-0000-000000000701")!, displayName: "Studio", lastEndpointDescription: nil, lastConnectedAt: nil, requiresPairing: false)
    private let sessionID = UUID(uuidString: "00000000-0000-0000-0000-0000000007AA")!

    nonisolated private static let codexSnapshot = RemoteCodexUsageSnapshot(
        account: .init(email: nil, plan: nil), session: .init(remainingPercent: 73, resetAt: nil),
        weekly: .init(remainingPercent: 40, resetAt: nil), resetCredits: .unavailable, creditBalance: .unavailable,
        source: .oauth, fetchedAt: Date(timeIntervalSince1970: 0), activity: nil
    )
    nonisolated private static let claudeSnapshot = RemoteClaudeUsageSnapshot(
        account: .init(email: nil, plan: nil), session: .init(remainingPercent: 12, resetAt: nil),
        weekly: .init(remainingPercent: 64, resetAt: nil), models: [], extraUsage: nil, fetchedAt: Date(timeIntervalSince1970: 0)
    )

    /// Customize is shown for a connected `studio`, and the three source tabs know its session.
    private func customizeState(_ entries: [MacCustomizeLayout.Entry]) -> RemoteAppFeature.State {
        var state = RemoteAppFeature.State(hasCompletedInitialSetup: true, tabConfiguration: .init())
        state.pairedMacs = [studio]
        state.selectedMacID = studio.id
        state.connectedMacIDs = [studio.id]
        state.activeSessionID = sessionID
        state.selectedPage = .customize
        state.customize.isActive = true
        state.customize.macID = studio.id
        state.customize.loadGeneration = 1
        state.customize.layout = MacCustomizeLayout(macID: studio.id, entries: entries)
        state.customize.storage = .loaded
        state.systemMonitor.selectedMacID = studio.id
        state.systemMonitor.connectionState = .authenticated
        state.codexUsage.selectedMacID = studio.id
        state.codexUsage.authenticatedSessionID = sessionID
        state.claudeUsage.selectedMacID = studio.id
        state.claudeUsage.authenticatedSessionID = sessionID
        return state
    }

    @Test func placingAStatusModuleStreamsSystemMonitorUntilCustomizeIsLeft() async {
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: customizeState([])) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "status.cpu", size: .small)])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible)
        #expect(store.state.systemMonitor.isStreaming)
        #expect(streaming.value == [true])

        await store.send(.pageSelected(.controls))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible == false)
        #expect(streaming.value == [true, false])
    }

    @Test func removingTheLastStatusModuleStopsStreaming() async {
        var state = customizeState([.init(id: "status.cpu", size: .small)])
        state.customize.isEditing = true
        state.systemMonitor.isVisible = true
        state.systemMonitor.isStreaming = true
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.customize(.removeTapped(id: "status.cpu")))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible == false)
        #expect(streaming.value == [false])
    }

    @Test func statusStreamingStopsInTheBackgroundAndResumesInTheForeground() async {
        var state = customizeState([.init(id: "status.memory", size: .wide)])
        state.systemMonitor.isVisible = true
        state.systemMonitor.isStreaming = true
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remoteConnection.setForegrounded = { _ in }
            $0.remoteIdleTimer.setIdleTimerDisabled = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.scenePhaseChanged(false))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible == false)
        await store.send(.scenePhaseChanged(true))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible)
        #expect(streaming.value == [false, true])
    }

    @Test func leavingCustomizeForTheSystemMonitorTabKeepsStreaming() async {
        var state = customizeState([.init(id: "status.cpu", size: .small)])
        state.systemMonitor.isVisible = true
        state.systemMonitor.isStreaming = true
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.systemMonitor))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible)
        #expect(streaming.value.contains(false) == false)
    }

    @Test func switchingBetweenCustomizeAndTheSystemMonitorTabDoesNotRerequestStreaming() async {
        var state = customizeState([.init(id: "status.cpu", size: .small)])
        state.systemMonitor.isVisible = true
        state.systemMonitor.isStreaming = true
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.systemMonitor))
        await store.settle()
        await store.send(.pageSelected(.customize))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible)
        #expect(store.state.systemMonitor.isStreaming)
        #expect(streaming.value.isEmpty)
    }

    /// Only real visibility changes reset freshness: page switches that keep the monitor visible and
    /// Customize demand changes must not flash placed status modules back to Loading while data is live.
    @Test func liveStatusModulesStayFreshAcrossPageSwitchesAndLayoutChanges() async {
        var state = customizeState([.init(id: "status.cpu", size: .small)])
        state.systemMonitor.isVisible = true
        state.systemMonitor.isStreaming = true
        state.systemMonitor.snapshot = SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.5))
        state.systemMonitor.hasFreshSnapshot = true
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.systemMonitor))
        await store.settle()
        await store.send(.pageSelected(.customize))
        await store.settle()
        #expect(store.state.systemMonitor.hasFreshSnapshot)

        let layout = MacCustomizeLayout(macID: studio.id, entries: [
            .init(id: "status.cpu", size: .small), .init(id: "status.memory", size: .wide),
        ])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.systemMonitor.hasFreshSnapshot)
        #expect(RemoteCustomizeStatusPresentation(metric: .cpu, state: store.state.systemMonitor).content != .loading)
        #expect(streaming.value.isEmpty)
    }

    @Test(arguments: [RemoteCustomizeAgent.codex, .claude])
    func switchingBetweenCustomizeAndTheAgentTabDoesNotRefetch(agent: RemoteCustomizeAgent) async {
        var state = customizeState([.init(id: "usage.\(agent.rawValue)", size: .wide)])
        state.codexUsage.isVisible = agent == .codex
        state.codexUsage.snapshot = agent == .codex ? Self.codexSnapshot : nil
        state.claudeUsage.isVisible = agent == .claude
        state.claudeUsage.snapshot = agent == .claude ? Self.claudeSnapshot : nil
        let fetches = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.fetchCodexUsage = { invocation in
                fetches.withValue { $0 += 1 }
                return .init(requestID: invocation.request.requestID, result: .success(Self.codexSnapshot))
            }
            $0.remoteConnection.fetchClaudeUsage = { invocation in
                fetches.withValue { $0 += 1 }
                return .init(requestID: invocation.request.requestID, result: .success(Self.claudeSnapshot))
            }
            $0.remoteConnection.setSystemMonitorStreaming = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(agent == .codex ? .codexUsage : .claudeUsage))
        await store.settle()
        await store.send(.pageSelected(.customize))
        await store.settle()
        #expect(fetches.value == 0)
        #expect(store.state.codexUsage.isVisible == (agent == .codex))
        #expect(store.state.claudeUsage.isVisible == (agent == .claude))
    }

    @Test func placingAUsageModuleFetchesOnlyThatAgent() async {
        let codexRequests = LockIsolated<[RemoteCodexUsageInvocation]>([])
        let store = TestStore(initialState: customizeState([])) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.fetchCodexUsage = { invocation in
                codexRequests.withValue { $0.append(invocation) }
                return .init(requestID: invocation.request.requestID, result: .success(Self.codexSnapshot))
            }
            $0.remoteConnection.fetchClaudeUsage = { _ in
                Issue.record("Claude usage must not be fetched without a Claude module")
                throw CancellationError()
            }
            $0.remotePersistence.saveCustomizeLayout = { _ in }
        }
        store.exhaustivity = .off

        let layout = MacCustomizeLayout(macID: studio.id, entries: [.init(id: "usage.codex", size: .wide)])
        await store.send(.customize(.layoutLoaded(1, studio.id, .loaded(layout))))
        await store.settle()
        #expect(store.state.codexUsage.isVisible)
        #expect(store.state.codexUsage.snapshot == Self.codexSnapshot)
        #expect(store.state.claudeUsage.isVisible == false)
        #expect(codexRequests.value.map(\.macID) == [studio.id])
        #expect(codexRequests.value.map(\.sessionID) == [sessionID])
    }

    @Test func tappingAPlacedUsageModuleRefreshesItThroughItsTabButNotWhileEditing() async {
        var state = customizeState([.init(id: "usage.claude", size: .small)])
        state.claudeUsage.isVisible = true
        let fetches = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.fetchClaudeUsage = { invocation in
                fetches.withValue { $0 += 1 }
                return .init(requestID: invocation.request.requestID, result: .success(Self.claudeSnapshot))
            }
        }
        store.exhaustivity = .off

        await store.send(.customize(.moduleOperated(.agentUsageRefreshTapped(.claude))))
        await store.settle()
        #expect(fetches.value == 1)
        #expect(store.state.claudeUsage.snapshot == Self.claudeSnapshot)
        #expect(store.state.paywall == nil)

        await store.send(.customize(.editTapped))
        await store.send(.customize(.moduleOperated(.agentUsageRefreshTapped(.claude))))
        await store.settle()
        #expect(fetches.value == 1)
    }

    @Test func customizeWithoutStatusOrUsageModulesStartsNothing() async {
        var state = customizeState([.init(id: "control.builtIn.2", size: .small)])
        state.selectedPage = .controls
        state.systemMonitor.snapshot = .init(timestamp: .now)
        let streaming = LockIsolated<[Bool]>([])
        let fetches = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            // The open gallery streams Sound Mixer and Brightness (existing behavior).
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
            $0.remoteConnection.fetchCodexUsage = { _ in fetches.withValue { $0 += 1 }; throw CancellationError() }
            $0.remoteConnection.fetchClaudeUsage = { _ in fetches.withValue { $0 += 1 }; throw CancellationError() }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.customize))
        await store.send(.customize(.addButtonTapped))   // the open gallery creates no demand for these
        await store.settle()
        #expect(store.state.systemMonitor.isVisible == false)
        #expect(store.state.codexUsage.isVisible == false)
        #expect(store.state.claudeUsage.isVisible == false)
        #expect(streaming.value.contains(true) == false)
        #expect(fetches.value == 0)
    }

    @Test func statusAndUsageModulesNeverAskForPlus() {
        let state = customizeState([.init(id: "status.cpu", size: .small), .init(id: "usage.codex", size: .wide)])
        #expect(state.customize.containsPlusModules == false)
    }

    @Test func selectingCustomizeWithStatusAndUsageModulesStartsTheirDataWithoutAskingForPlus() async {
        var state = customizeState([
            .init(id: "status.cpu", size: .small), .init(id: "usage.codex", size: .wide), .init(id: "usage.claude", size: .small),
        ])
        state.selectedPage = .controls
        let streaming = LockIsolated<[Bool]>([])
        let entitlementChecks = LockIsolated(0)
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remoteConnection.fetchCodexUsage = { invocation in
                .init(requestID: invocation.request.requestID, result: .success(Self.codexSnapshot))
            }
            $0.remoteConnection.fetchClaudeUsage = { invocation in
                .init(requestID: invocation.request.requestID, result: .success(Self.claudeSnapshot))
            }
            $0.remoteSubscription.currentEntitlement = {
                entitlementChecks.withValue { $0 += 1 }
                return .inactive
            }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.customize))
        await store.settle()
        #expect(store.state.systemMonitor.isVisible)
        #expect(store.state.systemMonitor.isStreaming)
        #expect(streaming.value == [true])
        #expect(store.state.codexUsage.snapshot == Self.codexSnapshot)
        #expect(store.state.claudeUsage.snapshot == Self.claudeSnapshot)
        #expect(store.state.plusAccess.refreshGeneration == 0)
        #expect(entitlementChecks.value == 0)
        #expect(store.state.paywall == nil)
    }

    @Test func leavingCustomizeCancelsAnInFlightUsageFetch() async {
        var state = customizeState([.init(id: "usage.codex", size: .wide)])
        state.selectedPage = .controls
        let store = TestStore(initialState: state) { RemoteAppFeature() } withDependencies: {
            $0.uuid = .incrementing
            $0.remoteConnection.setSystemMonitorStreaming = { _ in }
            // Never answers: only cancellation lets `settle()` finish.
            $0.remoteConnection.fetchCodexUsage = { _ in try await Task.never() }
        }
        store.exhaustivity = .off

        await store.send(.pageSelected(.customize))
        await store.receive(\.codexUsage.visibilityChanged)
        #expect(store.state.codexUsage.isVisible)
        #expect(store.state.codexUsage.isLoading)

        await store.send(.pageSelected(.controls))
        await store.settle()
        #expect(store.state.codexUsage.isVisible == false)
        #expect(store.state.codexUsage.isLoading == false)
        #expect(store.state.codexUsage.snapshot == nil)
    }

    @Test func theGalleryAsksForOneSnapshotToLearnAboutTheBattery() async {
        let streaming = LockIsolated<[Bool]>([])
        let store = TestStore(initialState: customizeState([])) { RemoteAppFeature() } withDependencies: {
            $0.remoteConnection.setSystemMonitorStreaming = { enabled in streaming.withValue { $0.append(enabled) } }
            $0.remoteConnection.setSoundMixerStreaming = { _ in }
            $0.remoteConnection.setBrightnessStreaming = { _ in }
        }
        store.exhaustivity = .off

        await store.send(.customize(.addButtonTapped))
        await store.settle()
        #expect(streaming.value == [true])
        #expect(store.state.customize.catalog.items.contains { $0.id == "status.battery" } == false)

        await store.send(.connectionEvent(.systemMonitor(studio.id, .init(timestamp: .now, battery: .unavailable))))
        await store.settle()
        #expect(store.state.customize.catalog.items.contains { $0.id == "status.battery" })
        // One snapshot is enough: the Mac must not keep sampling while the gallery stays open.
        #expect(streaming.value == [true, false])

        await store.send(.customize(.galleryDismissed))
        await store.settle()
        #expect(streaming.value == [true, false])
    }
}

private extension TestStore {
    /// Lets effect-delivered actions (and the effects they start) apply to `store.state`.
    /// With exhaustivity off, `finish()` alone leaves received actions unapplied until the next `send`.
    func settle() async {
        for _ in 0..<5 {
            await skipReceivedActions(strict: false)
            await finish()
        }
        await skipReceivedActions(strict: false)
    }
}
