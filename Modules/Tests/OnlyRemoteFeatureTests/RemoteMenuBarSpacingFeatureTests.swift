import ComposableArchitecture
import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

@MainActor
struct RemoteMenuBarSpacingFeatureTests {
    private let macID = UUID(uuidString: "00000000-0000-0000-0000-000000000901")!
    private let otherMacID = UUID(uuidString: "00000000-0000-0000-0000-000000000902")!
    private let sessionID = UUID(uuidString: "00000000-0000-0000-0000-0000000009AA")!

    private let bartender = RemoteMenuBarSpacingApp(id: "bartender|1|10", name: "Bartender", hasDockIcon: false, isPending: true)
    private let craft = RemoteMenuBarSpacingApp(id: "craft|2|20", name: "Craft", hasDockIcon: true, isPending: true)
    private let stats = RemoteMenuBarSpacingApp(id: "stats|3|30", name: "Stats", hasDockIcon: false, isPending: false)
    private let zoom = RemoteMenuBarSpacingApp(id: "zoom|4|40", name: "Zoom", hasDockIcon: true, isPending: true)
    private let call = RemoteMenuBarSpacingApp(
        id: "call|5|50", name: "Call Bar", hasDockIcon: false, isPending: true, needsCare: true
    )

    // MARK: Streaming

    @Test func visibleEntitledAuthenticatedStartsStreaming() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: idleState(isEntitled: true), spy: spy)

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isStreamRequested = true
        }
        await store.receive(.streamingResponse(.success(true))) { $0.isStreaming = true }
        #expect(await spy.streaming == [true])
    }

    @Test func hidingThePageStopsTheStream() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: streamingState(), spy: spy)

        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.isStreamRequested = false
            $0.isStreaming = false
        }
        await store.finish()
        #expect(await spy.streaming == [false])
    }

    @Test func snapshotEventsForOtherMacsIgnoredAndStaleRevisionsDropped() async {
        var state = streamingState()
        state.snapshot = nil
        let store = TestStore(initialState: state) { RemoteMenuBarSpacingFeature() }
        let current = makeSnapshot(revision: 5)

        await store.send(.connectionEvent(.menuBarSpacing(otherMacID, current)))
        await store.send(.connectionEvent(.menuBarSpacing(macID, current))) { $0.snapshot = current }
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 3, spacing: 2))))
        let sameRevision = makeSnapshot(revision: 5, spacing: 4)
        await store.send(.connectionEvent(.menuBarSpacing(macID, sameRevision))) { $0.snapshot = sameRevision }
        #expect(store.state.spacing == 4)
    }

    @Test func snapshotsIgnoredUntilStreamIsRequested() async {
        let store = TestStore(initialState: idleState(isEntitled: true)) { RemoteMenuBarSpacingFeature() }

        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot())))
    }

    // MARK: Older Macs

    @Test func anOlderMacShowsTheUpgradeMessageAndGetsNoCommands() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = TestStore(initialState: idleState(isEntitled: true)) { RemoteMenuBarSpacingFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.remoteConnection.setMenuBarSpacingStreaming = { _ in
                throw RemoteProtocolError(code: .upgradeRequired, message: "")
            }
            $0.remoteConnection.sendMenuBarSpacing = { await spy.recordCommand($0) }
        }

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isStreamRequested = true
        }
        await store.receive(.streamingResponse(.failure(.init(code: .upgradeRequired, message: "")))) {
            $0.availabilityMessage = "This Mac needs a newer OnlySwitch version to use Menu Bar Spacing."
        }

        await store.send(.spacingChanged(8))
        await store.send(.spacingCommitted)
        await store.send(.resetTapped)
        await store.send(.applyTapped)
        await clock.run(timeout: .seconds(10))
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    // MARK: Plus

    @Test func nonSubscribersSeeTheMacButCannotChangeIt() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: idleState(isEntitled: false), spy: spy, clock: clock)

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isStreamRequested = true
        }
        await store.receive(.streamingResponse(.success(true))) { $0.isStreaming = true }
        let snapshot = makeSnapshot()
        await store.send(.connectionEvent(.menuBarSpacing(macID, snapshot))) { $0.snapshot = snapshot }
        #expect(store.state.spacing == 12)

        // No draft, no open sheet and no command: only the request for Plus.
        for action in [RemoteMenuBarSpacingFeature.Action.spacingChanged(8), .resetTapped, .applyTapped] {
            await store.send(action)
            await store.receive(.delegate(.plusRequired))
        }
        // Releasing the slider neither sends nor asks a second time.
        await store.send(.spacingCommitted)
        await clock.run(timeout: .seconds(10))

        // Subscribing unlocks changes without restarting the stream.
        await store.send(.entitlementChanged(true)) { $0.isEntitled = true }
        await store.finish()
        #expect(await spy.streaming == [true])
        #expect(await spy.commands.isEmpty)
    }

    @Test func plusLapsingMidDragKeepsTheReleaseFromChangingTheMac() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)
        store.exhaustivity = .off

        await store.send(.spacingChanged(8))
        await clock.advance(by: RemoteMenuBarSpacingFeature.debounce)
        await store.receive(.commandFinished(nil))
        await store.send(.entitlementChanged(false))
        await store.send(.spacingCommitted)
        await clock.run(timeout: .seconds(10))
        await store.finish()
        #expect(await spy.commands == [.setSpacing(8)])
        #expect(store.state.draftSpacing == nil)
        #expect(store.state.isDragging == false)
        #expect(store.state.spacing == 12)
    }

    // MARK: Slider

    @Test func spacingDebouncesAndClamps() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)

        #expect(RemoteMenuBarSpacingFeature.debounce == .milliseconds(60))
        await store.send(.spacingChanged(20)) {
            $0.draftSpacing = 20
            $0.isDragging = true
        }
        await clock.advance(by: .milliseconds(30))
        await store.send(.spacingChanged(99)) { $0.draftSpacing = 24 }
        await clock.advance(by: .milliseconds(59))
        #expect(await spy.commands.isEmpty)
        await clock.advance(by: .milliseconds(1))
        await store.receive(.commandFinished(nil))
        #expect(await spy.commands == [.setSpacing(24)])

        await store.send(.spacingChanged(-3)) { $0.draftSpacing = 0 }
        await clock.advance(by: RemoteMenuBarSpacingFeature.debounce)
        await store.receive(.commandFinished(nil))
        #expect(await spy.commands == [.setSpacing(24), .setSpacing(0)])
    }

    /// The slider reports many positions for one whole number.
    @Test func repeatingTheSameNumberNeitherSendsAgainNorRestartsTheDebounce() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)

        await store.send(.spacingChanged(12))   // what the Mac already has
        await clock.run(timeout: .seconds(10))
        #expect(await spy.commands.isEmpty)

        await store.send(.spacingChanged(9)) {
            $0.draftSpacing = 9
            $0.isDragging = true
        }
        await clock.advance(by: .milliseconds(40))
        await store.send(.spacingChanged(9))
        await clock.advance(by: .milliseconds(20))
        await store.receive(.commandFinished(nil))
        await store.send(.spacingChanged(9))
        await clock.run(timeout: .seconds(10))
        #expect(await spy.commands == [.setSpacing(9)])
    }

    @Test func commitSendsImmediatelyAndOnlyOnce() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)

        await store.send(.spacingChanged(6)) {
            $0.draftSpacing = 6
            $0.isDragging = true
        }
        await store.send(.spacingCommitted) { $0.isDragging = false }
        await store.receive(.commandFinished(nil))
        await clock.run(timeout: .seconds(10))
        await store.receive(.draftExpired) { $0.draftSpacing = nil }
        #expect(await spy.commands == [.setSpacing(6)])
    }

    @Test func snapshotDoesNotOverrideActiveDrag() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: streamingState(), spy: spy)

        await store.send(.spacingChanged(6)) {
            $0.draftSpacing = 6
            $0.isDragging = true
        }
        let during = makeSnapshot(revision: 2, spacing: 20)
        await store.send(.connectionEvent(.menuBarSpacing(macID, during))) { $0.snapshot = during }
        #expect(store.state.spacing == 6)

        await store.send(.spacingCommitted) { $0.isDragging = false }
        await store.receive(.commandFinished(nil))
        let after = makeSnapshot(revision: 3, spacing: 6)
        await store.send(.connectionEvent(.menuBarSpacing(macID, after))) {
            $0.snapshot = after
            $0.draftSpacing = nil
        }
        #expect(store.state.spacing == 6)
    }

    @Test func resetReplacesAPendingSliderChange() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)
        store.exhaustivity = .off

        await store.send(.spacingChanged(6))
        await store.send(.resetTapped)
        await store.receive(.commandFinished(nil))
        await clock.run(timeout: .seconds(10))
        await store.finish()
        #expect(await spy.commands == [.reset])
    }

    /// Every spacing survives the trip through the 0...100 slider, and one step is one point.
    @Test(arguments: 0 ... 24)
    func sliderValuesMapToWholePoints(spacing: Int) {
        let value = RemoteMenuBarSpacingFeature.sliderValue(for: spacing)
        #expect((0 ... 100).contains(value))
        #expect(RemoteMenuBarSpacingFeature.spacing(forSliderValue: value) == spacing)
        #expect(RemoteMenuBarSpacingFeature.spacing(forSliderValue: value + 100.0 / 24) == min(24, spacing + 1))
        #expect(RemoteMenuBarSpacingFeature.spacing(forSliderValue: value - 100.0 / 24) == max(0, spacing - 1))
    }

    // MARK: Choosing apps

    @Test func applyAsksForTheListAndPreselectsOnlyFromTheAnswer() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        var state = streamingState()
        state.snapshot = makeSnapshot(apps: [bartender, craft, stats, call])
        let store = makeStore(initialState: state, spy: spy, clock: clock)

        await store.send(.applyTapped) {
            $0.isConfirming = true
            $0.appList = .requested
        }
        await store.receive(.commandFinished(nil))
        #expect(await spy.commands == [.refreshApps])

        // Sent by the Mac before the request reached it: finished, but not the answer.
        let onItsWay = makeSnapshot(revision: 2, apps: [bartender, craft, stats, call])
        await store.send(.connectionEvent(.menuBarSpacing(macID, onItsWay))) { $0.snapshot = onItsWay }
        await store.send(.selectionToggled(bartender.id))
        await store.send(.applyConfirmed)

        let updating = makeSnapshot(revision: 3, apps: [bartender, craft, stats, call], isUpdatingApps: true)
        await store.send(.connectionEvent(.menuBarSpacing(macID, updating))) {
            $0.snapshot = updating
            $0.appList = .updating
        }
        #expect(store.state.canConfirm == false)
        await store.send(.applyConfirmed)

        let answer = makeSnapshot(revision: 4, apps: [bartender, craft, stats, call])
        await store.send(.connectionEvent(.menuBarSpacing(macID, answer))) {
            $0.snapshot = answer
            $0.appList = .current
            // `call` still uses the old spacing, but quitting it can interrupt someone.
            $0.selection = [bartender.id, craft.id]
        }
        #expect(store.state.canConfirm)
        await store.finish()
        #expect(await spy.commands == [.refreshApps])
    }

    @Test func applyFlushesAWaitingSliderChangeAndWaitsForItsList() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)
        store.exhaustivity = .off

        await store.send(.spacingChanged(6))
        await store.send(.applyTapped)
        await store.receive(.commandFinished(nil))
        #expect(await spy.commands == [.setSpacing(6), .refreshApps])

        // An update that ends before the Mac has the new spacing says nothing about it.
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 2, isUpdatingApps: true))))
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 3))))
        #expect(store.state.appList == .updating)
        #expect(store.state.selection.isEmpty)
        #expect(store.state.spacing == 6)

        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 4, spacing: 6, isUpdatingApps: true))))
        #expect(store.state.draftSpacing == nil)
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 5, spacing: 6))))
        #expect(store.state.appList == .current)
        #expect(store.state.selection == [bartender.id, craft.id])
        await store.send(.confirmationDismissed)
        await clock.run(timeout: .seconds(30))
        await store.finish()
        #expect(await spy.commands == [.setSpacing(6), .refreshApps])
    }

    @Test func aLostAnswerOffersARetryAndALateOneIsStillTaken() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)
        store.exhaustivity = .off

        await store.send(.applyTapped)
        await store.receive(.commandFinished(nil))
        await clock.advance(by: RemoteMenuBarSpacingFeature.appListTimeout)
        await store.receive(.appListTimedOut)
        #expect(store.state.appList == .unanswered(sawUpdate: false))
        #expect(store.state.canConfirm == false)

        await store.send(.appListRetryTapped)
        #expect(store.state.appList == .requested)
        await store.receive(.commandFinished(nil))
        #expect(await spy.commands == [.refreshApps, .refreshApps])

        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 2, isUpdatingApps: true))))
        await clock.advance(by: RemoteMenuBarSpacingFeature.appListTimeout)
        await store.receive(.appListTimedOut)
        #expect(store.state.appList == .unanswered(sawUpdate: true))
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 3))))
        #expect(store.state.appList == .current)
        #expect(store.state.selection == [bartender.id, craft.id])
    }

    @Test func aRequestThatCannotBeSentOffersARetry() async {
        var state = confirmingState()
        state.appList = .requested
        let store = TestStore(initialState: state) { RemoteMenuBarSpacingFeature() }

        await store.send(.commandFinished(.init(code: .executionFailed, message: "Failed"))) {
            $0.commandError = "Failed"
            $0.appList = .unanswered(sawUpdate: false)
        }
    }

    @Test func anUpdateWhileTheSheetIsOpenMakesItWaitAgain() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: confirmingState(), spy: spy)
        store.exhaustivity = .off

        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 2, spacing: 4, isUpdatingApps: true))))
        #expect(store.state.appList == .updating)
        #expect(store.state.selection.isEmpty)
        await store.send(.applyConfirmed)
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 3, spacing: 4, apps: [zoom, stats]))))
        #expect(store.state.selection == [zoom.id])

        // A new spacing that is already judged replaces the choice too.
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 4, spacing: 8))))
        #expect(store.state.selection == [bartender.id, craft.id])
        await store.send(.confirmationDismissed)
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    @Test func anUnscannedListIsNotAnAnswer() async {
        var state = confirmingState()
        state.appList = .updating
        state.selection = []
        let store = TestStore(initialState: state) { RemoteMenuBarSpacingFeature() }

        let unscanned = makeSnapshot(revision: 2, appsStatus: .notScanned, apps: [])
        await store.send(.connectionEvent(.menuBarSpacing(macID, unscanned))) { $0.snapshot = unscanned }
        #expect(store.state.awaitsAppList)
    }

    @Test func losingAccessibilityClosesTheSheet() async {
        var state = confirmingState()
        state.appList = .updating
        let store = TestStore(initialState: state) { RemoteMenuBarSpacingFeature() }

        let denied = makeSnapshot(revision: 2, appsStatus: .needsAccessibility, apps: [])
        await store.send(.connectionEvent(.menuBarSpacing(macID, denied))) {
            $0.snapshot = denied
            $0.isConfirming = false
            $0.appList = .current
            $0.selection = []
        }
    }

    // MARK: After the release

    @Test func aLateSnapshotDoesNotMoveAReleasedSlider() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)

        await store.send(.spacingChanged(6)) {
            $0.draftSpacing = 6
            $0.isDragging = true
        }
        await store.send(.spacingCommitted) { $0.isDragging = false }
        await store.receive(.commandFinished(nil))
        let late = makeSnapshot(revision: 2, spacing: 10)
        await store.send(.connectionEvent(.menuBarSpacing(macID, late))) { $0.snapshot = late }
        #expect(store.state.spacing == 6)

        // The Mac never confirms: what it has is shown again.
        await clock.advance(by: .seconds(2))
        await store.receive(.draftExpired) { $0.draftSpacing = nil }
        #expect(store.state.spacing == 10)
    }

    @Test func aRunEndsTheDraft() async {
        var state = streamingState()
        state.draftSpacing = 6
        let store = TestStore(initialState: state) { RemoteMenuBarSpacingFeature() }

        let running = makeSnapshot(revision: 2, isApplying: true)
        await store.send(.connectionEvent(.menuBarSpacing(macID, running))) {
            $0.snapshot = running
            $0.draftSpacing = nil
        }
    }

    @Test func losingPlusForgetsTheDraft() async {
        var state = streamingState()
        state.draftSpacing = 6
        state.isDragging = true
        let store = TestStore(initialState: state) { RemoteMenuBarSpacingFeature() }

        await store.send(.entitlementChanged(false)) {
            $0.isEntitled = false
            $0.draftSpacing = nil
            $0.isDragging = false
        }
    }

    /// OnlySwitch counts revisions from 1 again after a relaunch.
    @Test func showingThePageAgainAcceptsARelaunchedMac() async {
        let spy = MenuBarSpacingConnectionSpy()
        var state = streamingState()
        state.snapshot = makeSnapshot(revision: 50)
        state.draftSpacing = 6
        let store = makeStore(initialState: state, spy: spy)
        store.exhaustivity = .off

        await store.send(.visibilityChanged(false))
        await store.send(.visibilityChanged(true))
        #expect(store.state.snapshot == nil)
        #expect(store.state.draftSpacing == nil)
        await store.receive(.streamingResponse(.success(true)))
        let relaunched = makeSnapshot(revision: 1, spacing: 3)
        await store.send(.connectionEvent(.menuBarSpacing(macID, relaunched)))
        #expect(store.state.snapshot == relaunched)
    }

    @Test func confirmingSendsExactlyTheShownAndSelectedAppsOnce() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: confirmingState(), spy: spy)

        await store.send(.selectionToggled(bartender.id)) { $0.selection = [craft.id] }
        await store.send(.selectionToggled(stats.id)) { $0.selection = [craft.id, stats.id] }
        await store.send(.selectionToggled("unknown|9|90"))   // not in the list
        await store.send(.applyConfirmed) {
            $0.isConfirming = false
            $0.selection = []
            $0.awaitsRun = true
        }
        await store.receive(.commandFinished(nil))
        await store.send(.applyConfirmed)   // a second tap while the sheet closes
        await store.skipInFlightEffects()
        // In the order of the list.
        #expect(await spy.commands == [.apply(appIDs: [craft.id, stats.id])])
    }

    @Test func aRefusedRunIsReported() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: confirmingState(), spy: spy, clock: clock)
        store.exhaustivity = .off

        await store.send(.applyConfirmed)
        await store.receive(.commandFinished(nil))
        // The Mac started looking for apps just before, so it refuses and sends no reply.
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 2, isUpdatingApps: true))))
        await clock.advance(by: RemoteMenuBarSpacingFeature.applyTimeout)
        await store.receive(.applyTimedOut)
        #expect(store.state.commandError != nil)
        #expect(store.state.awaitsRun == false)
        await store.finish()
    }

    @Test func aStartedRunIsNotReported() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: confirmingState(), spy: spy, clock: clock)
        store.exhaustivity = .off

        await store.send(.applyConfirmed)
        await store.receive(.commandFinished(nil))
        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 2, isApplying: true))))
        #expect(store.state.awaitsRun == false)
        await store.finish()
        await clock.advance(by: RemoteMenuBarSpacingFeature.applyTimeout)
        #expect(store.state.commandError == nil)
    }

    @Test func confirmingWithoutASelectionSendsNothing() async {
        let spy = MenuBarSpacingConnectionSpy()
        var state = confirmingState()
        state.selection = []
        let store = makeStore(initialState: state, spy: spy)

        await store.send(.applyConfirmed)
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    @Test func newlyListedAppsStayUnselectedAndChoicesSurviveSnapshots() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: confirmingState(), spy: spy)

        await store.send(.selectionToggled(bartender.id)) { $0.selection = [craft.id] }
        let refreshed = makeSnapshot(revision: 2, apps: [bartender, craft, stats, zoom])
        await store.send(.connectionEvent(.menuBarSpacing(macID, refreshed))) { $0.snapshot = refreshed }
        #expect(store.state.selection == [craft.id])

        await store.send(.selectionToggled(zoom.id)) { $0.selection = [craft.id, zoom.id] }
        await store.send(.applyConfirmed) {
            $0.isConfirming = false
            $0.selection = []
            $0.awaitsRun = true
        }
        await store.receive(.commandFinished(nil))
        #expect(await spy.commands == [.apply(appIDs: [craft.id, zoom.id])])
        await store.skipInFlightEffects()
    }

    /// The user confirms what the sheet shows: an app that left the list is not sent, and it does not
    /// come back selected.
    @Test func appsThatLeaveTheListLoseTheirSelection() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: confirmingState(), spy: spy)

        let without = makeSnapshot(revision: 2, apps: [bartender, stats])
        await store.send(.connectionEvent(.menuBarSpacing(macID, without))) {
            $0.snapshot = without
            $0.selection = [bartender.id]
        }
        let back = makeSnapshot(revision: 3)
        await store.send(.connectionEvent(.menuBarSpacing(macID, back))) { $0.snapshot = back }

        await store.send(.applyConfirmed) {
            $0.isConfirming = false
            $0.selection = []
            $0.awaitsRun = true
        }
        await store.receive(.commandFinished(nil))
        #expect(await spy.commands == [.apply(appIDs: [bartender.id])])
        await store.skipInFlightEffects()
    }

    // MARK: Closing without sending

    @Test func dismissingTheSheetSendsNothing() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: confirmingState(), spy: spy)

        await store.send(.confirmationDismissed) {
            $0.isConfirming = false
            $0.selection = []
        }
        await store.send(.applyConfirmed)
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    enum ConnectionChange: CaseIterable, Sendable { case offline, revoked, connecting, sessionStarted }

    @Test(arguments: ConnectionChange.allCases)
    func aConnectionChangeClosesTheSheetAndSendsNothing(change: ConnectionChange) async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        var state = confirmingState()
        state.commandError = "Failed"
        let store = makeStore(initialState: state, spy: spy, clock: clock)
        let event: (UUID) -> RemoteConnectionEvent = { id in
            switch change {
            case .offline: .offline(id, nil)
            case .revoked: .revoked(id)
            case .connecting: .connecting(id)
            case .sessionStarted: .sessionStarted(id, sessionID)
            }
        }

        await store.send(.connectionEvent(event(otherMacID)))   // another Mac: the sheet stays open
        await store.send(.connectionEvent(event(macID))) {
            $0.connectionState = switch change {
            case .offline: .offline(nil)
            case .revoked: .revoked
            case .connecting, .sessionStarted: .connecting
            }
            $0.isStreamRequested = false
            $0.isStreaming = false
            $0.snapshot = nil
            $0.commandError = nil
            $0.isConfirming = false
            $0.selection = []
        }
        await store.send(.applyConfirmed)
        await clock.run(timeout: .seconds(10))
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    @Test func losingPlusClosesTheSheetAndSendsNothing() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: confirmingState(), spy: spy)

        await store.send(.entitlementChanged(false)) {
            $0.isEntitled = false
            $0.isConfirming = false
            $0.selection = []
        }
        // A tap that was already on its way may ask for Plus, but must not restart anything.
        store.exhaustivity = .off
        await store.send(.applyConfirmed)
        await store.finish()
        #expect(await spy.commands.isEmpty)
        #expect(await spy.streaming.isEmpty)
    }

    @Test func confirmingWithoutAStreamSendsNothing() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: confirmingState(), spy: spy)
        store.exhaustivity = .off

        await store.send(.visibilityChanged(false))
        await store.send(.applyConfirmed)
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    @Test func reconnectingCancelsAPendingChangeAndRestreamsWhenAuthenticated() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        let store = makeStore(initialState: streamingState(), spy: spy, clock: clock)

        await store.send(.spacingChanged(6)) {
            $0.draftSpacing = 6
            $0.isDragging = true
        }
        await store.send(.connectionEvent(.connecting(macID))) {
            $0.connectionState = .connecting
            $0.isStreamRequested = false
            $0.isStreaming = false
            $0.snapshot = nil
            $0.draftSpacing = nil
            $0.isDragging = false
        }
        await clock.run(timeout: .seconds(10))
        #expect(await spy.commands.isEmpty)

        await store.send(.connectionEvent(.authenticated(macID))) {
            $0.connectionState = .authenticated
            $0.isStreamRequested = true
        }
        await store.receive(.streamingResponse(.success(true))) { $0.isStreaming = true }
        #expect(await spy.streaming == [true])
    }

    // MARK: While apps reopen

    @Test func nothingIsSentWhileTheMacReopensApps() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        var state = streamingState()
        state.snapshot = makeSnapshot(isApplying: true)
        let store = makeStore(initialState: state, spy: spy, clock: clock)

        await store.send(.applyTapped)
        await store.send(.spacingChanged(6))
        await store.send(.spacingCommitted)
        await store.send(.resetTapped)
        await clock.run(timeout: .seconds(10))
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    /// Someone started a run at the Mac while the sheet was open here.
    @Test func confirmingDuringARunSendsNothing() async {
        let spy = MenuBarSpacingConnectionSpy()
        let store = makeStore(initialState: confirmingState(), spy: spy)
        store.exhaustivity = .off

        await store.send(.connectionEvent(.menuBarSpacing(macID, makeSnapshot(revision: 2, isApplying: true))))
        await store.send(.applyConfirmed)
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    @Test func commandsIgnoredBeforeTheFirstSnapshot() async {
        let spy = MenuBarSpacingConnectionSpy()
        let clock = TestClock()
        var state = streamingState()
        state.snapshot = nil
        let store = makeStore(initialState: state, spy: spy, clock: clock)

        await store.send(.spacingChanged(6))
        await store.send(.spacingCommitted)
        await store.send(.resetTapped)
        await store.send(.applyTapped)
        await clock.run(timeout: .seconds(10))
        await store.finish()
        #expect(await spy.commands.isEmpty)
    }

    @Test func commandFailureIsSurfacedAndClearedBySuccess() async {
        let store = TestStore(initialState: streamingState()) { RemoteMenuBarSpacingFeature() }

        await store.send(.commandFinished(.init(code: .executionFailed, message: "Failed"))) {
            $0.commandError = "Failed"
        }
        await store.send(.commandFinished(nil)) { $0.commandError = nil }
    }

    // MARK: Helpers

    private func makeStore(
        initialState: RemoteMenuBarSpacingFeature.State,
        spy: MenuBarSpacingConnectionSpy,
        clock: TestClock<Duration> = TestClock()
    ) -> TestStoreOf<RemoteMenuBarSpacingFeature> {
        TestStore(initialState: initialState) { RemoteMenuBarSpacingFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.remoteConnection.setMenuBarSpacingStreaming = { await spy.recordStreaming($0) }
            $0.remoteConnection.sendMenuBarSpacing = { await spy.recordCommand($0) }
        }
    }

    private func idleState(isEntitled: Bool) -> RemoteMenuBarSpacingFeature.State {
        var state = RemoteMenuBarSpacingFeature.State()
        state.selectedMacID = macID
        state.connectionState = .authenticated
        state.isEntitled = isEntitled
        return state
    }

    private func streamingState() -> RemoteMenuBarSpacingFeature.State {
        var state = idleState(isEntitled: true)
        state.isVisible = true
        state.isStreamRequested = true
        state.isStreaming = true
        state.snapshot = makeSnapshot()
        return state
    }

    /// The sheet as `applyTapped` leaves it, with the pending apps preselected.
    private func confirmingState() -> RemoteMenuBarSpacingFeature.State {
        var state = streamingState()
        state.isConfirming = true
        state.selection = [bartender.id, craft.id]
        return state
    }

    private func makeSnapshot(
        revision: UInt64 = 1,
        spacing: Int = 12,
        appsStatus: RemoteMenuBarSpacingSnapshot.AppsStatus = .complete,
        apps: [RemoteMenuBarSpacingApp]? = nil,
        isApplying: Bool = false,
        isUpdatingApps: Bool = false
    ) -> RemoteMenuBarSpacingSnapshot {
        .fixture(
            revision: revision, spacing: spacing, appsStatus: appsStatus, apps: apps ?? [bartender, craft, stats],
            isApplying: isApplying, isUpdatingApps: isUpdatingApps
        )
    }
}

extension RemoteMenuBarSpacingSnapshot {
    static func fixture(
        revision: UInt64 = 1,
        spacing: Int = 12,
        appsStatus: AppsStatus = .complete,
        apps: [RemoteMenuBarSpacingApp] = [],
        isApplying: Bool = false,
        isUpdatingApps: Bool = false
    ) -> Self {
        .init(
            revision: revision,
            spacing: spacing,
            appsStatus: appsStatus,
            apps: apps,
            manualNames: [],
            ownAppIsPending: false,
            isApplying: isApplying,
            completed: 0,
            total: isApplying ? apps.count : 0,
            problems: [],
            isUpdatingApps: isUpdatingApps
        )
    }
}

private actor MenuBarSpacingConnectionSpy {
    private(set) var streaming: [Bool] = []
    private(set) var commands: [RemoteMenuBarSpacingCommand] = []

    func recordStreaming(_ enabled: Bool) { streaming.append(enabled) }
    func recordCommand(_ command: RemoteMenuBarSpacingCommand) { commands.append(command) }
}
