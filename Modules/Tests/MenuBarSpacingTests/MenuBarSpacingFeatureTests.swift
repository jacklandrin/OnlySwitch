import ComposableArchitecture
import Foundation
import Testing
@testable import MenuBarSpacing

@MainActor
struct MenuBarSpacingFeatureTests {
    private let clock = TestClock()
    private let hostID = UUID()

    private func makeStore(_ fake: FakeSpacingClient) -> StoreOf<MenuBarSpacingFeature> {
        Store(initialState: MenuBarSpacingFeature.State()) {
            MenuBarSpacingFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.menuBarSpacingClient = fake.client
        }
    }

    /// A store whose first host has loaded the value and the list of apps.
    private func loadedStore(_ fake: FakeSpacingClient) async -> StoreOf<MenuBarSpacingFeature> {
        let store = makeStore(fake)
        store.send(.appeared(hostID: hostID))
        await waitUntil {
            store.savedSpacing == fake.stored.value && store.owners == fake.owners.value && store.isScanning == false
        }
        return store
    }

    // MARK: - Hosts

    @Test func onlyTheFirstHostLoadsAndNothingScansPeriodically() async {
        let fake = FakeSpacingClient(stored: 10)
        let store = await loadedStore(fake)
        #expect(store.spacing == 10)
        store.send(.appeared(hostID: UUID()))
        await clock.advance(by: .seconds(3_600))
        #expect(store.hosts.count == 2)
        #expect(fake.loadCount.value == 1)
        #expect(fake.scanCount.value == 1)
        #expect(fake.events.isEmpty)
    }

    @Test func lastHostSavesAnOpenDraftAtOnce() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        let other = UUID()
        store.send(.appeared(hostID: other))
        store.send(.spacingChanged(4))
        store.send(.disappeared(hostID: other))
        await settle(clock)
        #expect(fake.startedSaves.isEmpty)
        store.send(.disappeared(hostID: hostID))
        await waitUntil { fake.stored.value == 4 }
        await clock.advance(by: .seconds(1))
        #expect(fake.startedSaves == [4])
    }

    @Test func leavingWithoutAChangeSavesNothing() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.disappeared(hostID: hostID))
        await clock.advance(by: .seconds(1))
        #expect(fake.startedSaves.isEmpty)
        #expect(store.hosts.isEmpty)
    }

    @Test func outOfRangeValueIsShownClampedAndNeverRewritten() async {
        let fake = FakeSpacingClient(stored: 40)
        let store = makeStore(fake)
        store.send(.appeared(hostID: hostID))
        await waitUntil { store.spacing == 24 }
        store.send(.spacingCommitted)
        store.send(.disappeared(hostID: hostID))
        await clock.advance(by: .seconds(1))
        #expect(fake.startedSaves.isEmpty)
    }

    @Test func refreshScansAgain() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        fake.owners.setValue(.init(status: .incomplete, apps: [.sample("d")], manualNames: ["Helper"]))
        await fake.scanGate.close()
        store.send(.refresh)
        #expect(store.isScanning)
        await fake.scanGate.open()
        await waitUntil { store.isScanning == false }
        #expect(store.owners == fake.owners.value)
    }

    // MARK: - Saving

    @Test func movingTheSliderSavesTheLastValueAfter300Milliseconds() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.spacingChanged(6))
        await settle(clock)
        await clock.advance(by: .milliseconds(200))
        store.send(.spacingChanged(4))
        #expect(store.spacing == 4)
        await settle(clock)
        await clock.advance(by: .milliseconds(299))
        #expect(fake.startedSaves.isEmpty)
        await clock.advance(by: .milliseconds(1))
        await waitUntil { store.savedSpacing == 4 }
        #expect(fake.startedSaves == [4])
        #expect(store.ownAppIsPending)
        await waitUntil { fake.scanCount.value == 2 }
    }

    @Test func committingSavesAtOnceAndOnlyOnce() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.spacingChanged(4))
        store.send(.spacingCommitted)
        await waitUntil { store.savedSpacing == 4 }
        await clock.advance(by: .seconds(1))
        #expect(fake.startedSaves == [4])
    }

    @Test(arguments: [(-3.0, 0), (99.0, 24)])
    func sliderValuesAreClamped(value: Double, expected: Int) async {
        let store = await loadedStore(FakeSpacingClient())
        store.send(.spacingChanged(value))
        #expect(store.spacing == expected)
    }

    @Test func resetSavesTheDefault() async {
        let fake = FakeSpacingClient(stored: 4)
        let store = await loadedStore(fake)
        #expect(store.isDefault == false)
        store.send(.resetTapped)
        #expect(store.spacing == 16)
        #expect(store.isDefault)
        await settle(clock)
        await clock.advance(by: .milliseconds(300))
        await waitUntil { store.savedSpacing == 16 }
        #expect(fake.startedSaves == [16])
    }

    @Test func failedSaveReturnsToTheStoredValueUntilASaveWorks() async {
        let fake = FakeSpacingClient(stored: 10)
        let store = await loadedStore(fake)
        fake.failsSaving.setValue(true)
        store.send(.spacingChanged(4))
        store.send(.spacingCommitted)
        await waitUntil { store.saveFailed && store.spacing == 10 }
        #expect(store.savedSpacing == 10)

        fake.failsSaving.setValue(false)
        store.send(.spacingChanged(6))
        store.send(.spacingCommitted)
        await waitUntil { store.savedSpacing == 6 }
        #expect(store.saveFailed == false)
        #expect(store.spacing == 6)
    }

    @Test(arguments: [true, false])
    func responseForAnOlderValueKeepsTheNewerDraft(olderSaveFails: Bool) async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        await fake.saveGate.close()
        fake.failsSaving.setValue(olderSaveFails)
        store.send(.spacingChanged(4))
        store.send(.spacingCommitted)
        await waitUntil { fake.startedSaves == [4] }
        store.send(.spacingChanged(8))
        await fake.saveGate.open()
        await settle(clock)
        #expect(store.spacing == 8)

        fake.failsSaving.setValue(false)
        await clock.advance(by: .seconds(1))
        await waitUntil { store.savedSpacing == 8 }
        #expect(store.spacing == 8)
        #expect(fake.stored.value == 8)
    }

    @Test func lateLoadKeepsADraft() async {
        let fake = FakeSpacingClient(stored: 10)
        await fake.loadGate.close()
        let store = makeStore(fake)
        store.send(.appeared(hostID: hostID))
        await waitUntil { fake.loadCount.value == 1 }
        store.send(.spacingChanged(4))
        await fake.loadGate.open()
        await waitUntil { store.isLoaded }
        #expect(store.spacing == 4)
    }

    // MARK: - Permission

    @Test func withoutPermissionOnlyTheSliderWorks() async {
        let fake = FakeSpacingClient(owners: .init(status: .needsAccessibility, apps: [], manualNames: []))
        let store = await loadedStore(fake)
        #expect(store.pendingApps.isEmpty)
        #expect(store.canApply == false)
        store.send(.applyTapped)
        #expect(store.isConfirming == false)
        store.send(.applyRequested(ids: ["a"]))
        #expect(store.isApplying == false)
        store.send(.spacingChanged(4))
        store.send(.spacingCommitted)
        await waitUntil { store.savedSpacing == 4 }
        store.send(.openSettingsTapped)
        await waitUntil { fake.openSettingsCount.value == 1 }
        #expect(fake.applied.isEmpty)
    }

    // MARK: - Confirming

    @Test func applyTappedPreselectsPendingAppsAndQuitsNothing() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        #expect(store.pendingApps.map(\.id) == ["a", "b"])
        #expect(store.canApply)
        store.send(.applyTapped)
        #expect(store.isConfirming)
        #expect(store.selection == ["a", "b"])
        await clock.advance(by: .seconds(60))
        #expect(fake.applied.isEmpty)
        #expect(store.isApplying == false)
    }

    @Test func onlyTheConfirmedSelectionIsApplied() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.applyTapped)
        store.send(.selectionToggled(id: "a"))
        store.send(.selectionToggled(id: "c"))
        store.send(.selectionToggled(id: "unknown"))
        store.send(.applyConfirmed)
        #expect(store.isConfirming == false)
        #expect(store.isApplying)
        await waitUntil { fake.applied.isEmpty == false }
        #expect(fake.applied.map { $0.sorted() } == [["b", "c"]])
    }

    @Test func appsFoundWhileConfirmingAreNotAddedToTheSelection() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.applyTapped)
        fake.owners.setValue(.init(status: .complete, apps: [.sample("b"), .sample("new")], manualNames: []))
        store.send(.refresh)
        await waitUntil { store.owners == fake.owners.value }
        store.send(.applyConfirmed)
        await waitUntil { fake.applied.isEmpty == false }
        #expect(fake.applied == [["b"]])
    }

    @Test func dismissedConfirmationQuitsNothingEvenIfConfirmedLater() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.applyTapped)
        store.send(.confirmationDismissed)
        #expect(store.isConfirming == false)
        store.send(.applyConfirmed)
        await settle(clock)
        #expect(fake.applied.isEmpty)
        #expect(store.isApplying == false)
    }

    @Test func emptySelectionQuitsNothing() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.applyTapped)
        store.send(.selectionToggled(id: "a"))
        store.send(.selectionToggled(id: "b"))
        store.send(.applyConfirmed)
        await settle(clock)
        #expect(fake.applied.isEmpty)
        #expect(store.isApplying == false)
    }

    // MARK: - Applying

    @Test func unknownIDsAreIgnored() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.applyRequested(ids: []))
        store.send(.applyRequested(ids: ["unknown"]))
        await settle(clock)
        #expect(fake.applied.isEmpty)
        #expect(store.isApplying == false)
        store.send(.applyRequested(ids: ["unknown", "a"]))
        await waitUntil { fake.applied.isEmpty == false }
        #expect(fake.applied == [["a"]])
    }

    @Test func secondApplyIsIgnoredDuringARun() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.applyRequested(ids: ["a"]))
        #expect(store.isApplying)
        store.send(.applyRequested(ids: ["b"]))
        store.send(.applyTapped)
        store.send(.applyConfirmed)
        await waitUntil { fake.applied.isEmpty == false }
        store.send(.applyRequested(ids: ["b"]))
        await settle(clock)
        #expect(fake.applied == [["a"]])
        #expect(store.canApply == false)
    }

    @Test func finishedRunKeepsItsReportScansAndAllowsAnotherRun() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.applyRequested(ids: ["a", "b"]))
        await waitUntil { fake.applied.count == 1 }
        let progress = MenuBarSpacingReport(total: 2, results: ["a": .reopened], isFinished: false)
        fake.report(progress)
        await waitUntil { store.report == progress }
        #expect(store.isApplying)
        fake.finishRun(["a": .reopened, "b": .stillRunning])
        await waitUntil { store.isApplying == false && fake.scanCount.value == 2 }
        #expect(store.report?.results == ["a": .reopened, "b": .stillRunning])
        await waitUntil { store.isScanning == false }
        store.send(.applyRequested(ids: ["b"]))
        await waitUntil { fake.applied.count == 2 }
        #expect(fake.applied.last == ["b"])
    }

    @Test func runIsFollowedAfterTheLastHostLeft() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.applyRequested(ids: ["a"]))
        await waitUntil { fake.applied.count == 1 }
        store.send(.disappeared(hostID: hostID))
        await settle(clock)
        #expect(store.isApplying)
        fake.finishRun(["a": .reopened])
        await waitUntil { store.isApplying == false }
    }

    @Test func openDraftIsSavedBeforeAnyAppIsQuit() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.spacingChanged(4))
        store.send(.applyRequested(ids: ["a"]))
        await waitUntil { fake.applied.isEmpty == false }
        #expect(fake.events == [.saveStarted(4), .saved(4), .applied(["a"])])
    }

    @Test func failedSaveQuitsNothing() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        fake.failsSaving.setValue(true)
        store.send(.spacingChanged(4))
        store.send(.applyRequested(ids: ["a"]))
        await waitUntil { store.saveFailed && store.isApplying == false }
        await clock.advance(by: .seconds(60))
        #expect(fake.applied.isEmpty)
    }

    @Test func failureOfASaveAlreadyUnderWayQuitsNothing() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        await fake.saveGate.close()
        fake.failsSaving.setValue(true)
        store.send(.spacingChanged(4))
        store.send(.spacingCommitted)
        await waitUntil { fake.startedSaves.isEmpty == false }
        store.send(.applyRequested(ids: ["a"]))
        await settle(clock)
        #expect(fake.applied.isEmpty)
        await fake.saveGate.open()
        await waitUntil { store.saveFailed && store.isApplying == false }
        await clock.advance(by: .seconds(60))
        #expect(fake.applied.isEmpty)
    }

    @Test func spacingCannotChangeDuringARun() async {
        let fake = FakeSpacingClient(stored: 10)
        let store = await loadedStore(fake)
        store.send(.applyRequested(ids: ["a"]))
        store.send(.spacingChanged(4))
        store.send(.resetTapped)
        await clock.advance(by: .seconds(1))
        #expect(store.spacing == 10)
        #expect(fake.startedSaves.isEmpty)
    }

    // MARK: - Relaunching OnlySwitch

    @Test func relaunchNeedsItsOwnConfirmation() async {
        let fake = FakeSpacingClient()
        fake.relaunchSucceeds.setValue(false)
        let store = await loadedStore(fake)
        store.send(.relaunchTapped)
        #expect(store.isConfirmingRelaunch)
        store.send(.confirmationDismissed)
        #expect(store.isConfirmingRelaunch == false)
        await settle(clock)
        #expect(fake.relaunchCount.value == 0)

        store.send(.relaunchTapped)
        store.send(.relaunchConfirmed)
        #expect(store.isConfirmingRelaunch == false)
        await waitUntil { store.relaunchFailed }
        #expect(fake.relaunchCount.value == 1)
        #expect(fake.applied.isEmpty)
    }

    /// Quitting OnlySwitch during a run could leave another app closed.
    @Test func relaunchIsImpossibleDuringARun() async {
        let fake = FakeSpacingClient()
        let store = await loadedStore(fake)
        store.send(.relaunchTapped)
        store.send(.applyRequested(ids: ["a"]))
        store.send(.relaunchConfirmed)
        store.send(.relaunchTapped)
        store.send(.relaunchConfirmed)
        await settle(clock)
        #expect(fake.relaunchCount.value == 0)
    }
}
